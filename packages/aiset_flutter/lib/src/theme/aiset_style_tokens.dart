/// The declarative style-token parser of the Flutter editor layer
/// (`SPEC_.md` amendment 47, stage-4 slice S4a): turns a host-supplied
/// flat token map into an [AisetTheme], with lenient coercion and an
/// honest diagnostic list.
///
/// Amendment 47's rule is "parsing is lenient at the edges and honest
/// in failure". [AisetStyleTokens.fromMap] is therefore total: it
/// never throws and never rejects the document, and it recognises
/// ONLY the keys of [AisetStyleTokens.keys]. Unknown keys are ignored
/// (that is what "lenient" means); every ignored or malformed
/// input is still NAMED in [AisetStyleTokens.diagnostics] (that is
/// what "honest" means). The parser prints and logs nothing itself —
/// the reporting decision belongs to the caller, per amendment 47:
/// the host or the example reads [diagnostics] and decides whether a
/// line is a `debugPrint`, a banner, or a test failure. The same
/// split as amendment 20's theme integration: this layer resolves
/// tokens, the host decides where the result goes and what to say
/// about it.
///
/// [AisetStyleTokens.applyTo] — and the top-level
/// [aisetThemeFromTokens] shorthand — build the resolved theme. Both
/// start from an explicit base (default [AisetTheme.fallback]) and
/// replace ONLY the tokens the map actually names. The merge is per
/// TOKEN, unlike [AisetTheme.of]'s per-facet lookup precedence, so one
/// token in one category never drops the other tokens of that
/// category. A malformed value is not a "fallback" the parser
/// invents — it is simply NOT APPLIED, and the base theme's own value
/// for that token stays in force. The parser never fabricates a value
/// that is not in the map.
///
/// What this slice does NOT do: it reads no file and no settings
/// document (the host parses its own JSON5/JSON and hands the map
/// over), it installs no theme, it draws no banner, and it changes no
/// shipped rendering. Amendment 47's `accentColor` token has a home
/// here ([AisetColors.accent]) and no paint site yet — the
/// default-palette redesign that amendment 47 also
/// asks for is a separate decision.
library;

// `Color`, `TextStyle` and `ThemeData` come from the Material import
// the token layer already uses; see the note in `aiset_theme.dart` —
// this layer REQUIRES no Material control (`SPEC.md` amendment 17).
// No `dart:io`, no plugin, no third-party package: the parser is pure
// Dart over a local hex grammar.
import 'package:flutter/material.dart';

import 'aiset_theme.dart';

// -- the token vocabulary ----------------------------------------------------
//
// The key lists below are the parser's whole vocabulary, and
// [AisetStyleTokens.keys] is what makes any other key an
// "unknown key". The spacing keys repeat the names
// [AisetSpacing] and [AisetRadii] already use (`indent`, `edge`,
// `inset`, `gutter`, `chipGap`); the color, font and density keys are
// amendment 47's own role names. Keep the lists and
// [AisetStyleTokens.keys] in step when the vocabulary grows, and keep
// [AisetStyleTokens.applyTo]'s rules in step with them.

/// Color-role keys: the value is a `#RRGGBB`/`#AARRGGBB` hex string.
const List<String> _colorKeys = <String>[
  'backgroundColor',
  'textColor',
  'secondaryTextColor',
  'accentColor',
  'highlightColor',
  'errorColor',
  'borderColor',
];

/// Font-size keys: the value is a positive number of logical pixels.
/// `fontSize` is the base, the rest are per-role overrides.
const List<String> _fontKeys = <String>[
  'fontSize',
  'titleFontSize',
  'labelFontSize',
  'captionFontSize',
  'fieldFontSize',
  'controlFontSize',
  'sectionHeaderFontSize',
];

/// Spacing and radius keys: the value is a non-negative number.
const List<String> _lengthKeys = <String>[
  'indent',
  'edge',
  'inset',
  'gutter',
  'chipGap',
  'radius',
];

/// The density key: the value is one of the three
/// [AisetDensityLevel] keywords.
const String _densityKey = 'density';

/// The whole vocabulary as one set.
const Set<String> _knownKeys = <String>{
  ..._colorKeys,
  ..._fontKeys,
  ..._lengthKeys,
  _densityKey,
};

// -- the shipped sizes the base rescale reads --------------------------------
//
// The literals the typography facet defaults to, restated here ON
// PURPOSE: when one role is overridden, the OTHER roles rescale
// against the size the theme shipped with, not against whatever the
// base facet happens to hold. `aiset_theme.dart` keeps the originals
// and `test/theme_aiset_test.dart` pins both sides, so a restyle that
// forgets this table fails a test instead of silently skewing the
// ratios.
const double _kShippedLabelSize = 11;
const double _kShippedCaptionSize = 12;
const double _kShippedControlSize = 13;
const double _kShippedSectionHeaderSize = 13;
const double _kShippedFieldSize = 14;

/// The shipped size of every role key that HAS one. `titleFontSize`
/// and `captionEmphasized` are deliberately absent: `title` ships
/// weight-only and inherits its size (the deliberate style-less-lines
/// rule of the retired interim palette), and `captionEmphasized` is
/// the caption at `w600` — both follow their base roles instead.
const Map<String, double> _kShippedFontSizes = <String, double>{
  'labelFontSize': _kShippedLabelSize,
  'captionFontSize': _kShippedCaptionSize,
  'fieldFontSize': _kShippedFieldSize,
  'controlFontSize': _kShippedControlSize,
  'sectionHeaderFontSize': _kShippedSectionHeaderSize,
};

/// The three density levels amendment 47 names, expressed as a
/// vertical row-padding scale. The values continue the existing system
/// instead of inventing one: [compact] IS the shipped
/// [AisetDensity.compact] variant's padding (half the interim row
/// padding), [comfortable] IS the shipped default, and [expanded]
/// applies the same half-step unit upward (`4.0 + 2.0`).
/// Horizontal padding is a separate knob and no token of this
/// vocabulary touches it.
enum AisetDensityLevel {
  /// Half the default vertical room: the most rows on screen.
  compact(2.0),

  /// The shipped default vertical room.
  comfortable(4.0),

  /// One half-step of vertical room above the default.
  expanded(6.0);

  const AisetDensityLevel(this.rowVertical);

  /// A tree row's vertical padding at this level.
  final double rowVertical;

  /// The keyword a token map uses for this level.
  String get tokenName {
    switch (this) {
      case AisetDensityLevel.compact:
        return 'compact';
      case AisetDensityLevel.comfortable:
        return 'comfortable';
      case AisetDensityLevel.expanded:
        return 'expanded';
    }
  }

  /// The level the token value [text] names, or `null` for
  /// anything else. Matching is case- and whitespace-insensitive; a
  /// non-[String] never matches.
  static AisetDensityLevel? parse(Object? text) {
    if (text is! String) return null;
    final name = text.trim().toLowerCase();
    for (final level in AisetDensityLevel.values) {
      if (level.tokenName == name) return level;
    }
    return null;
  }
}

/// A parsed and validated style-token map
/// (`SPEC_.md` amendment 47). Immutable; built only through
/// [AisetStyleTokens.fromMap].
///
/// The instance answers two questions and nothing else: which tokens
/// the map actually carried ([colors], [baseFontSize],
/// [fontRoleSizes], [lengths], [density], [hasToken]), and which
/// inputs it chose not to apply ([diagnostics], [ignoredKeys],
/// [malformedKeys], [isEmpty]). [applyTo] turns the first answer into
/// an [AisetTheme].
///
/// A token is present ONLY when the map named it with a usable value:
/// there is no `false`/`0` stand-in for "absent", and no coercion that
/// turns `"#nope"` into a color.
@immutable
class AisetStyleTokens {
  /// Parses the flat token map [raw] leniently. The parameter type is
  /// what a decoded JSON5/JSON document hands over, and a
  /// `Map<String, dynamic>` is assignable to it.
  ///
  /// Total and non-throwing (amendment 47): a value that is absent,
  /// wrong-typed, out of range or malformed is SKIPPED and named in
  /// [diagnostics] — never thrown, never a reason to reject the whole
  /// document, because the token keeps its base-theme value.
  /// A color value that is not a [String] at all is rejected as a
  /// type mismatch rather than stringified:
  /// `{'accentColor': 0xFF0063B1}` is almost certainly a mistake, and
  /// reporting it is worth more than guessing its alpha.
  ///
  /// An empty map yields [isEmpty] tokens and no diagnostics:
  /// amendment 47's "total parse failure" is the caller's read of the
  /// JSON, and this parser's answer to an unusable map is
  /// [applyTo] returning the base theme untouched.
  factory AisetStyleTokens.fromMap(Map<Object?, Object?> raw) {
    final ignored = <String>[];
    final malformed = <String>[];
    final notes = <String>[];
    final colors = <String, Color>{};
    final fontRoles = <String, double>{};
    final lengths = <String, double>{};
    double? baseSize;
    AisetDensityLevel? densityLevel;

    // Entries are visited in the map's own iteration order, so the
    // diagnostic list reads like the document it came from.
    for (final entry in raw.entries) {
      final key = entry.key;
      if (key is! String) {
        // Not a name at all: still reported, never
        // dropped, and not attributed to any vocabulary token.
        ignored.add('<non-String key>');
        notes.add('unknown key ignored: $key');
        continue;
      }
      if (!_knownKeys.contains(key)) {
        ignored.add(key);
        notes.add('unknown key ignored: $key');
        continue;
      }
      final value = entry.value;
      if (_colorKeys.contains(key)) {
        final color = _parseColor(value);
        if (color == null) {
          ignored.add(key);
          malformed.add(key);
          // A String that is not hex is the interesting case
          // ("'oops'", "'#12'"), so it keeps its quotes; a value that
          // is not a String at all is the wrong SHAPE, so the line
          // states the required grammar instead of echoing it.
          notes.add(value is String
              ? "invalid hex for $key: '${value.trim()}'"
              : '$key must be a #RRGGBB or #AARRGGBB hex string');
          continue;
        }
        colors[key] = color;
      } else if (_fontKeys.contains(key)) {
        final size = _parseNum(value, positive: true);
        if (size == null) {
          ignored.add(key);
          malformed.add(key);
          // One message per rule: the key is named and the
          // value is in `ignoredKeys`, so the line states the rule the
          // value broke. A NaN/infinite number reads oddly but the
          // message is still true, and the grammar stays small enough
          // for a caller to match on it.
          notes.add('$key must be a positive number');
          continue;
        }
        if (key == 'fontSize') {
          baseSize = size;
        } else {
          fontRoles[key] = size;
        }
      } else if (key == _densityKey) {
        final level = AisetDensityLevel.parse(value);
        if (level == null) {
          ignored.add(key);
          malformed.add(key);
          notes.add('invalid density: $value');
          continue;
        }
        densityLevel = level;
      } else {
        final length = _parseNum(value, positive: false);
        if (length == null) {
          ignored.add(key);
          malformed.add(key);
          notes.add('$key must be a non-negative number');
          continue;
        }
        lengths[key] = length;
      }
    }

    return AisetStyleTokens._(
      colors: Map<String, Color>.unmodifiable(colors),
      baseFontSize: baseSize,
      fontRoleSizes: Map<String, double>.unmodifiable(fontRoles),
      lengths: Map<String, double>.unmodifiable(lengths),
      density: densityLevel,
      ignoredKeys: List<String>.unmodifiable(ignored),
      malformedKeys: List<String>.unmodifiable(malformed),
      diagnostics: List<String>.unmodifiable(notes),
    );
  }

  const AisetStyleTokens._({
    required this.colors,
    required this.baseFontSize,
    required this.fontRoleSizes,
    required this.lengths,
    required this.density,
    required this.ignoredKeys,
    required this.malformedKeys,
    required this.diagnostics,
  });

  /// The flat key set this parser recognises — the vocabulary as
  /// data, so a host can check its own document's keys against it
  /// before shipping it.
  static const Set<String> keys = _knownKeys;

  /// The parsed color roles, keyed by TOKEN name
  /// (`accentColor`, not [AisetColors.accent]). Only usable
  /// values are in here.
  final Map<String, Color> colors;

  /// The base font size, or `null` when the map carried no usable
  /// `fontSize`.
  final double? baseFontSize;

  /// The per-role font-size overrides, keyed by token name
  /// (`labelFontSize`). Absolute sizes, not offsets.
  final Map<String, double> fontRoleSizes;

  /// The accepted spacing/radius values, keyed by token name
  /// (`indent` … `radius`; `fontSize` lives in [baseFontSize]).
  final Map<String, double> lengths;

  /// The named density level, or `null` when the map carried no
  /// usable `density`.
  final AisetDensityLevel? density;

  /// Every input the parser did not apply: each unknown key by
  /// name, each vocabulary key whose value was malformed, and one
  /// `<non-String key>` marker per rejected non-String key.
  final List<String> ignoredKeys;

  /// The subset of [ignoredKeys] that WAS in [keys] but carried an
  /// unusable value — amendment 47's "falls back to its default" set,
  /// where the default is [applyTo]'s base theme. An unknown key like
  /// `foregroundColor` appears in [ignoredKeys] and NOT here,
  /// because it is unknown rather than broken.
  final List<String> malformedKeys;

  /// One line per ignored or malformed input, in the map's own
  /// iteration order, in these exact formats (`…` is the token name,
  /// `…` the rejected value):
  ///
  ///  * `unknown key ignored: …` — a key outside [keys]; a non-String
  ///    key reports its `toString` as the name;
  ///  * `invalid hex for …: '…'` — a [String] color value that is not
  ///    `#RRGGBB`/`#AARRGGBB` (the value keeps its quotes and is
  ///    trimmed, so an empty or whitespace-only value stays visible);
  ///  * `… must be a #RRGGBB or #AARRGGBB hex string` — a color value
  ///    that is not a [String] at all;
  ///  * `… must be a positive number` — `fontSize` or a role override
  ///    that is not a finite number `> 0` (covers a wrong type, a
  ///    zero/negative, and `NaN`/infinity alike);
  ///  * `… must be a non-negative number` — a spacing or radius token
  ///    that is not a finite number `>= 0`, same coverage;
  ///  * `invalid density: …` — a `density` value outside the three
  ///    keywords.
  ///
  /// A malformed line names the rule the value broke rather
  /// than echoing every rejected value (the value is already in
  /// [ignoredKeys]/[malformedKeys] by key); the color line
  /// is the one exception because the exact hex text is the
  /// diagnosis.
  ///
  /// This list is the whole reporting surface of this layer: the
  /// caller decides whether a line becomes a log entry, a visible
  /// banner, or a test failure (amendment 47's "reported … not
  /// silently").
  final List<String> diagnostics;

  /// True when the map applied nothing at all — the parser's view of
  /// amendment 47's "total parse failure", which the caller answers
  /// with the built-in default theme ([applyTo] over no base).
  bool get isEmpty =>
      colors.isEmpty &&
      baseFontSize == null &&
      fontRoleSizes.isEmpty &&
      lengths.isEmpty &&
      density == null;

  /// Whether the map carried a usable value for the vocabulary token
  /// [key]; `false` for a key outside [keys].
  bool hasToken(String key) {
    if (_colorKeys.contains(key)) return colors.containsKey(key);
    if (_fontKeys.contains(key)) {
      return key == 'fontSize'
          ? baseFontSize != null
          : fontRoleSizes.containsKey(key);
    }
    if (key == _densityKey) return density != null;
    return lengths.containsKey(key);
  }

  /// The [AisetTheme] resolved over [base]: every token this instance
  /// carries replaces the base's value FOR THAT TOKEN and everything
  /// else stays the base's. A null [base] means
  /// [AisetTheme.fallback], the shipped default set.
  ///
  /// The merge is per token, never per facet — setting
  /// `errorColor` alone leaves the base's other six colors in
  /// place. A host with its own theme passes it here, which is
  /// also how amendment 47's precedence between its two inputs is
  /// expressed: the caller declares the order by choosing the base
  /// and the map (last write wins in the ordinary Dart sense).
  ///
  /// Colors are one-to-one role writes; `radius` sets both corner
  /// roles because the vocabulary has one "control radius" and
  /// [AisetRadii] has two; `density` sets `rowVertical`
  /// only (see [AisetDensityLevel]). Typography needs the most
  /// explanation, so the rules are stated in full:
  ///
  ///  * a role override (`labelFontSize` and friends) sets that role's
  ///    size absolutely and keeps the rest of its shape — the weights
  ///    are never touched;
  ///  * `fontSize` SCALES every sized role proportionally from its
  ///    shipped size rather than stamping one number on all of them:
  ///    a base of 20 must not silently flatten the
  ///    label/caption/field hierarchy the facet exists to carry. The
  ///    factor is `fontSize / _kShippedFieldSize` (14), i.e.
  ///    amendment 47's "base font size" read as the size of body/field
  ///    text. A test that re-derives the ratios should read
  ///    14 from [_kShippedFontSizes] rather than copy it;
  ///  * `title` has no shipped size (it inherits), so `fontSize` gives
  ///    it that size outright and `titleFontSize` overrides it;
  ///  * `captionEmphasized` follows the caption's resolved size (it IS
  ///    the caption at `w600`), whether that came from a
  ///    `captionFontSize` override or the base rescale. It takes no
  ///    token of its own and a `titleFontSize` override does
  ///    NOT move it — the emphasized caption belongs to the caption
  ///    tier, not the title's;
  ///  * a role override always wins over the rescale.
  ///
  /// The motion facet takes no token of this vocabulary, so the
  /// result's [AisetMotion] is the base's member and
  /// [AisetTheme.copyWith] keeps it identical.
  AisetTheme applyTo({AisetTheme? base}) {
    final from = base ?? AisetTheme.fallback;
    return from.copyWith(
      colors: _applyColors(from.colors),
      typography: _applyTypography(from.typography),
      spacing: _applySpacing(from.spacing),
      radii: _applyRadii(from.radii),
      density: _applyDensity(from.density),
    );
  }

  /// The colors facet with the parsed roles written in.
  AisetColors _applyColors(AisetColors base) {
    return base.copyWith(
      shellBackground: colors['backgroundColor'],
      fieldText: colors['textColor'],
      secondaryText: colors['secondaryTextColor'],
      accent: colors['accentColor'],
      revealHighlight: colors['highlightColor'],
      error: colors['errorColor'],
      border: colors['borderColor'],
    );
  }

  /// The typography facet with the base rescale and the role
  /// overrides applied over it. See [applyTo] for the rules.
  AisetTypography _applyTypography(AisetTypography base) {
    final size = baseFontSize;

    /// The final size of the role named by [token]: its absolute
    /// override, else its shipped size scaled by `fontSize`, else
    /// `null` for "leave the base's shape alone".
    double? role(String token) {
      final override = fontRoleSizes[token];
      if (override != null) return override;
      final shipped = _kShippedFontSizes[token];
      if (shipped == null || size == null) return null;
      return shipped * size / _kShippedFieldSize;
    }

    final titleOverride = fontRoleSizes['titleFontSize'];
    final caption = role('captionFontSize');
    return base.copyWith(
      title: _sized(base.title, titleOverride ?? size),
      caption: _sized(base.caption, caption),
      captionEmphasized: _sized(base.captionEmphasized, caption),
      label: _sized(base.label, role('labelFontSize')),
      field: _sized(base.field, role('fieldFontSize')),
      control: _sized(base.control, role('controlFontSize')),
      sectionHeader: _sized(base.sectionHeader, role('sectionHeaderFontSize')),
    );
  }

  /// [style] with [size] as its font size, or [style] untouched when
  /// [size] is null. Never fabricates: `null` in, same style out.
  /// [TextStyle.copyWith] keeps every other property of the shape,
  /// which is what makes the weights independent of this
  /// vocabulary.
  TextStyle _sized(TextStyle style, double? size) {
    if (size == null) return style;
    return style.copyWith(fontSize: size);
  }

  /// The spacing facet with the vocabulary's indent and gap
  /// tokens written in; the scale's other thirteen values stay the
  /// base's.
  AisetSpacing _applySpacing(AisetSpacing base) {
    return base.copyWith(
      indent: lengths['indent'],
      edge: lengths['edge'],
      inset: lengths['inset'],
      gutter: lengths['gutter'],
      chipGap: lengths['chipGap'],
    );
  }

  /// The radii facet with `radius` in both corner roles: the facet
  /// separates chip from button, the vocabulary names one "control
  /// radius", so the one token sets both. The hairline border width is
  /// not a radius and no token touches it.
  AisetRadii _applyRadii(AisetRadii base) {
    final value = lengths['radius'];
    if (value == null) return base;
    return base.copyWith(chip: value, button: value);
  }

  /// The density facet: the level's vertical room, the base facet's
  /// horizontal padding.
  AisetDensity _applyDensity(AisetDensity base) {
    final level = density;
    if (level == null) return base;
    return base.copyWith(rowVertical: level.rowVertical);
  }

  @override
  String toString() {
    return 'AisetStyleTokens(${colors.length} colors, '
        '${lengths.length} lengths, ${fontRoleSizes.length} font overrides, '
        '${density == null ? 'no density' : density!.tokenName}, '
        '${diagnostics.length} diagnostics)';
  }
}

/// Parses the style-token map [raw] and resolves it over [base] —
/// amendment 47's `AisetTheme.fromTokens` in its top-level form, the
/// one that can also hand back the diagnostics through
/// [AisetStyleTokens.fromMap].
///
/// ```dart
/// final map = jsonDecode(styleDocument) as Map<String, dynamic>;
/// final theme = aisetThemeFromTokens(map);
/// runApp(AisetSettingsApp(
///   controller: controller,
///   theme: AisetTheme.themeDataWith(ThemeData.fallback(), theme: theme),
/// ));
/// ```
///
/// The host reads and decodes its own style document (and, for the
/// settings-driven half of amendment 47, the same keys coming from
/// user settings) — this layer touches no storage and no settings
/// pointer. [base] declares the precedence: leave it out to put the
/// tokens over the shipped defaults, or pass the host's own theme to
/// put them over that.
///
/// The result is always usable: an empty or wholly malformed map
/// yields [base] unchanged, which is amendment 47's "a total parse
/// failure yields the built-in default theme". The reason, if any, is
/// in [AisetStyleTokens.diagnostics]; this function reports nothing
/// on its own, by design.
AisetTheme aisetThemeFromTokens(
  Map<Object?, Object?> raw, {
  AisetTheme? base,
}) {
  return AisetStyleTokens.fromMap(raw).applyTo(base: base);
}

// -- the coercions -----------------------------------------------------------

/// The one color syntax amendment 47 allows: `#RRGGBB`, or
/// `#AARRGGBB` with an explicit alpha. Surrounding whitespace is
/// trimmed. A six-digit value parses as opaque (`FF` alpha
/// inserted), which is what that form means everywhere else.
/// Returns `null` for anything else, including an empty string and a
/// non-[String] — the caller reports it.
Color? _parseColor(Object? value) {
  if (value is! String) return null;
  final text = value.trim();
  if (!_hexColorPattern.hasMatch(text)) return null;
  final digits = text.substring(1);
  final argb = digits.length == 6 ? 'FF$digits' : digits;
  return Color(int.parse(argb, radix: 16));
}

final RegExp _hexColorPattern = RegExp(r'^#(?:[0-9A-Fa-f]{6}|[0-9A-Fa-f]{8})$');

/// Reads a number token. Accepts a [num] (the decoded-JSON case) and a
/// [String] that parses as a finite number (the hand-written-map
/// case); strings are trimmed. Rejects `NaN`/infinity. With
/// [positive] the value must be `> 0` — zero is rejected because a
/// zero font size is a rendering bug, not a design choice — otherwise
/// it must be `>= 0`.
double? _parseNum(Object? value, {required bool positive}) {
  double? parsed;
  if (value is num) {
    parsed = value.toDouble();
  } else if (value is String) {
    parsed = double.tryParse(value.trim());
  }
  if (parsed == null) return null;
  if (parsed.isNaN || parsed.isInfinite) return null;
  if (positive) return parsed > 0 ? parsed : null;
  return parsed >= 0 ? parsed : null;
}
