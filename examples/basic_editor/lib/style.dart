/// The visual-style glue of `examples/basic_editor`
/// (`SPEC_.md` amendment 47, stage-4 slice S4d).
///
/// Amendment 47 asks for TWO style inputs that resolve into
/// ONE [AisetTheme]:
///
///  1. the host's style token document — here
///     `assets/style.json5`, read like the other tracked
///     seed assets — and
///  2. the optional user settings that carry the SAME keys — here
///     the `theme` section of the settings document.
///
/// The precedence is host-decided, and this file is where the
/// host decides it: the style document resolves over the
/// shipped defaults first, then the settings section resolves
/// OVER that, per token. So a key the user stores
/// wins, and a key the user does not store keeps the
/// file's value. That second rule is why the `theme`
/// children in the descriptor declare no `default`: a
/// materialized default would enter the effective tree and
/// outrank the file for a key nobody ever touched.
///
/// Both inputs are parsed LENIENTLY and reported HONESTLY, which
/// is amendment 47's other rule. The library's
/// [AisetStyleTokens] parser never throws and never rejects a
/// document; it names what it refused to apply in
/// [AisetStyleTokens.diagnostics] and prints nothing itself. This
/// example is the caller that decides what happens to those
/// lines — here `debugPrint`, see `main.dart`. A style document
/// that is not readable JSON5 at all is amendment 47's total
/// parse failure: the shipped default theme stands and the
/// reason is one diagnostic line, never a crash and never silence.
///
/// Amendment 48.2 (T-91d2a) gives the same two inputs a SECOND
/// BRIGHTNESS: [resolveStyle] answers a light AND a dark
/// variant. The brightness rule, in one sentence: a
/// COLOR token from the style document or the settings applies to
/// the LIGHT variant only; a brightness-NEUTRAL token (a font size,
/// `density`, a spacing, a radius) applies to BOTH. The dark
/// variant therefore keeps the user's type and geometry
/// choices over the shipped `AisetTheme.defaultDark` palette, and a
/// light-tuned accent stored in settings can never contaminate the
/// dark scheme. See [resolveStyle] and [withoutColorTokens].
///
/// Reading the settings section goes through the CURRENT
/// authorized snapshot and its EFFECTIVE tree
/// (`AisetSnapshot.effectiveAtPointer`), so the user's stored
/// values and any host-resolved placeholder reach the theme the
/// same way they reach the editor. No secret is involved: the
/// `theme` section declares none, and nothing here reads
/// `sourceText` or `document` — both of which throw for a
/// principal without the secret-read permission.
library;

import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:flutter/services.dart' show rootBundle;

/// The tracked style token asset of this example.
const String kStyleAssetPath = 'assets/style.json5';

/// The pointer of the user's style section inside the settings
/// document. Its children are named with the very token keys of
/// [AisetStyleTokens.keys].
const String kStyleSettingsPointer = '/theme';

/// The host's style token document AS READ at startup: its raw
/// [text], or the [problem] that kept it from being read.
///
/// A document that could not be read is amendment 47's total parse
/// failure answered explicitly: the shipped default theme stands and
/// [problem] becomes a diagnostic line.
final class StyleDocument {
  /// A readable document ([text]) or an unreadable one ([problem]).
  const StyleDocument({this.text, this.problem = ''});

  /// The raw JSON5/JSON text, or `null` when there is none.
  final String? text;

  /// Why the document was not read; empty when it was.
  final String problem;
}

/// Reads [kStyleAssetPath] through `rootBundle` — the same route the
/// two seed assets take, so the native and the Web build
/// resolve the identical bytes and the runtime flow stays
/// unchanged.
Future<StyleDocument> readStyleDocument() async {
  try {
    return StyleDocument(text: await rootBundle.loadString(kStyleAssetPath));
  } on Object catch (failure) {
    return StyleDocument(
        problem: 'the style document "$kStyleAssetPath" was not read: '
        '$failure');
  }
}

/// The resolved theme variants plus the honest report of everything
/// that was NOT applied to get them.
final class StyleResolution {
  /// Builds a resolution result.
  const StyleResolution({
    required this.theme,
    required this.dark,
    required this.diagnostics,
  });

  /// The LIGHT variant to install — always usable, never null
  /// (amendment 47's fallback rule). Named [theme] because it is
  /// the one variant the amendment-47 resolution produced
  /// before amendment 48.2 added the dark half.
  final AisetTheme theme;

  /// The DARK variant to install (amendment 48.2, T-91d2a), built by
  /// [resolveStyle] under the brightness rules stated there.
  final AisetTheme dark;

  /// One line per ignored or malformed token, plus one line per input
  /// this layer could not read at all, in resolution order: the style
  /// document's lines first, then the settings section's. Empty when
  /// everything applied. Both variants share one report: a token the
  /// parser refuses is refused for both, and a color token the dark
  /// variant withholds by rule is withheld, not refused, and so is
  /// reported nowhere.
  final List<String> diagnostics;
}

/// The token map [map] with its style COLOR keys removed; the
/// remaining (brightness-neutral: font size, spacing,
/// radius, density) keys keep their values and their order.
/// "Which keys are colors" is answered by the library's own
/// parse — [AisetStyleTokens.colors] is keyed by exactly the
/// color token names — so the filter cannot drift
/// from a vocabulary the package may grow. A color key
/// whose VALUE was malformed is not in [AisetStyleTokens.colors]
/// and so stays in the map; it is refused again by the next
/// parse exactly as it was by the first, which changes
/// nothing (and its diagnostic was already reported once, by
/// the full-map parse in [resolveStyle]).
///
/// A `null` [map] answers `null` so the resolution pipeline can
/// pass its "no input" marker straight through.
Map<Object?, Object?>? withoutColorTokens(Map<Object?, Object?>? map) {
  if (map == null) return null;
  final colorKeys = AisetStyleTokens.fromMap(map).colors.keys;
  return <Object?, Object?>{
    for (final entry in map.entries)
      if (!colorKeys.contains(entry.key)) entry.key: entry.value,
  };
}

/// Decodes the JSON5 style token document [text] into the flat map
/// [AisetStyleTokens.fromMap] consumes.
///
/// Absent [text] is NOT a failure — amendment 47 lets a host
/// have a settings-driven style only — so it answers an
/// empty map with an empty problem. A text that is present but is
/// not valid JSON5, or not a single object, IS amendment 47's total
/// parse failure: it answers `null` plus a one-line
/// [problem], because "a fallback is reported, not
/// silent". A JSON style document is valid JSON5, so a host that
/// prefers plain `.json` needs no change here; this example ships
/// JSON5 with comments because that is what its other two assets are.
({Map<Object?, Object?>? map, String problem}) parseStyleDocument(
  String? text, {
  String origin = kStyleAssetPath,
}) {
  if (text == null) {
    return (map: const <Object?, Object?>{}, problem: '');
  }
  final Object? value;
  try {
    value = Json5Document(text, origin: origin).storedValue();
  } on Json5ParseException catch (failure) {
    return (
      map: null,
      problem: 'style document was not read: ${failure.message}',
    );
  }
  if (value is! Map) {
    return (
      map: null,
      problem: 'style document must be one object; nothing was read from it',
    );
  }
  return (map: value.cast<Object?, Object?>(), problem: '');
}

/// The user's style section, read out of [snapshot]'s EFFECTIVE tree.
///
/// Answers the token map, or `null` when the document carries no
/// usable section — the absent path answers the resolver's missing
/// sentinel, and a section that is not an object is not a token map
/// either. [presentButNotObject] says which of the two it was, so
/// [resolveStyle] can report a broken section instead of treating it
/// as an absent one.
///
/// The map is passed to the token parser VERBATIM, so a stored
/// value the vocabulary rejects (`accentColor: "red"`, a `null`
/// the descriptor's own type check would refuse) is reported by
/// the parser instead of being quietly reinterpreted here.
/// "No override for this key" is the key being ABSENT — which is how
/// the editor's remove path leaves it.
({Map<Object?, Object?>? map, bool presentButNotObject})
    settingsStyleSection(AisetSnapshot? snapshot) {
  if (snapshot == null) {
    return (map: null, presentButNotObject: false);
  }
  final Object? section = snapshot.effectiveAtPointer(kStyleSettingsPointer);
  if (section is Map) {
    return (map: section.cast<Object?, Object?>(), presentButNotObject: false);
  }
  return (
    map: null,
    presentButNotObject: section != null && !isMissing(section),
  );
}

/// Resolves amendment 47's two inputs into the light and dark
/// theme variants the host installs.
///
/// [styleText] is the raw content of the host's style document and
/// [snapshot] the settings state to read the user's section from —
/// either may be absent, and the answer is still a usable theme. The
/// precedence is declared ONCE, here: the settings tokens are applied
/// over the document theme, which is itself applied over the shipped
/// defaults.
///
/// Amendment 48.2's brightness rule (design decision
/// D5, T-91d2a): the style FILE and the settings `theme`
/// section are LIGHT-tuned inputs, so for the
/// DARK variant their COLOR tokens are withheld and
/// only the brightness-NEUTRAL tokens (fontSize and the
/// per-role sizes, density, spacing, radius) apply, over the
/// shipped [AisetTheme.defaultDark] palette. The two
/// variants therefore share the user's geometry and type
/// choices, while each keeps its own brightness's colors —
/// a light-tuned accent stored in settings can
/// never contaminate the dark scheme.
StyleResolution resolveStyle({
  required String? styleText,
  required AisetSnapshot? snapshot,
}) {
  final diagnostics = <String>[];

  // Input 1: the style document, over the shipped defaults.
  final file = parseStyleDocument(styleText);
  if (file.problem.isNotEmpty) diagnostics.add(file.problem);
  final fileTokens =
      AisetStyleTokens.fromMap(file.map ?? const <Object?, Object?>{});
  diagnostics.addAll(fileTokens.diagnostics);
  final fromFile = fileTokens.applyTo();

  // Input 2: the user's section, OVER input 1.
  final section = settingsStyleSection(snapshot);
  if (section.presentButNotObject) {
    // Worth one line: without it the user's edit looks
    // silently ignored.
    diagnostics.add('the "$kStyleSettingsPointer" settings section is not '
        'an object; the style document keeps its values');
  }
  final settingsMap = section.map;
  final settingsTokens =
      AisetStyleTokens.fromMap(settingsMap ?? const <Object?, Object?>{});
  diagnostics.addAll(settingsTokens.diagnostics);

  // The LIGHT variant: the full amendment-47 precedence,
  // settings over file over the shipped defaults.
  final light = settingsTokens.applyTo(base: fromFile);

  // The DARK variant (D5): the same two inputs, neutral tokens
  // only, over the shipped DARK palette. `AisetTheme.defaultDark`
  // differs from the light default in its colors alone, so
  // applying the (neutral-only) file and settings maps over
  // defaultDark yields exactly the dark palette carrying the
  // user's type/geometry choices.
  final neutralFile = AisetStyleTokens.fromMap(
      withoutColorTokens(file.map) ?? const <Object?, Object?>{});
  final neutralSettings = AisetStyleTokens.fromMap(
      withoutColorTokens(settingsMap) ?? const <Object?, Object?>{});
  final dark = neutralSettings.applyTo(
    base: neutralFile.applyTo(base: AisetTheme.defaultDark),
  );

  return StyleResolution(
    theme: light,
    dark: dark,
    diagnostics: List<String>.unmodifiable(diagnostics),
  );
}

