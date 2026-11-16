part of 'descriptor.dart';

/// Reports one problem with a localized-text value.
///
/// [wrongValueType] distinguishes a value that is neither of the two
/// accepted forms from a wrapper that is present but malformed inside, so
/// the diagnostic carries the accurate code.
typedef DescriptorTextIssue = void Function(
    String path, String message, bool wrongValueType);

/// A host-supplied translation of descriptor text.
///
/// [key] is the text's translation key and [language] is the
/// normalized BCP-47 tag being rendered; the return value is the
/// translation or `null` when the host has none.
///
/// The key is the `key` member of a localized-text wrapper
/// (`SPEC_.md` amendment 46) or, for the plain string form, the string
/// itself — the literal-text path keeps working for compatibility and is
/// not the recommended one. The signature already addresses text by key,
/// so amendment 46 needs no change to it and existing hosts, such as
/// the descriptor's own translators, are unaffected.
typedef DescriptorTranslator = String? Function(String key, String language);

/// The user-facing text of a descriptor `description` or `title`, in
/// either of the two forms of `SPEC_.md` amendment 41.
///
/// * [DescriptorText.plain] — a string, which doubles as its own
///   translation key and is shown verbatim when nothing translates it.
/// * [LocalizedText] — the wrapper `{ default, text, key }` mapping
///   normalized language tags to strings and optionally carrying the
///   stable translation key of the text (`SPEC_.md` amendment 46).
///
/// A resolved value is never passed through a later step again, and a
/// locale-unaware reader always gets a string: [resolve] with no locale
/// returns the default-language text.
sealed class DescriptorText {
  /// Sealed base for the two descriptor text forms.
  const DescriptorText();

  /// The stable translation key of this text, or `null` when the descriptor
  /// names none. For the plain string form this is the string itself:
  /// amendment 46 keeps the literal-text translation path working while
  /// pointing new descriptors at an explicit `key`.
  String? get translationKey;

  /// The text a reader with no locale preference displays: the
  /// default-language entry of a [LocalizedText], or the string itself.
  String get defaultText;

  /// The text shown to a reader of [language], optionally translated by a
  /// host [translator].
  ///
  /// Resolution order (`SPEC_.md` amendment 46, which qualifies
  /// amendment 41 R5): when the text has a key, the host translation of
  /// that key for [language]; otherwise the entry for [language]; otherwise
  /// the host translation of the key for the default language; otherwise the
  /// default-language entry; otherwise the string itself. A value produced
  /// at one step is never fed to a later step.
  String resolve({String? language, DescriptorTranslator? translator});

  /// The form used in diagnostics and envelopes.
  String get form;
}

/// The string form of descriptor text, which is also its translation key.
final class PlainText extends DescriptorText {
  /// Creates the string form.
  const PlainText(this.text);

  /// The text as written in the descriptor.
  final String text;

  @override
  String get defaultText => text;

  /// The literal text itself (`SPEC_.md` amendment 46).
  @override
  String? get translationKey => text;

  @override
  String resolve({String? language, DescriptorTranslator? translator}) {
    if (translator != null && language != null) {
      final translated = translator(text, language);
      if (translated != null && translated.isNotEmpty) return translated;
    }
    return text;
  }

  @override
  String get form => 'string';

  @override
  bool operator ==(Object other) => other is PlainText && other.text == text;

  @override
  int get hashCode => text.hashCode;

  @override
  String toString() => 'PlainText($text)';
}

/// The language-tagged wrapper form:
/// `{ default: 'en', text: { en: …, ru: … }, key: 'settings.retries' }`.
final class LocalizedText extends DescriptorText {
  /// Creates a wrapper. [entries] is keyed by normalized BCP-47 tag,
  /// [defaultLanguage] is the language a locale-unaware reader gets,
  /// [declaredDefault] is the `default` key when the descriptor named one,
  /// and [key] is the optional stable translation key of the text
  /// (`SPEC_.md` amendment 46).
  const LocalizedText({
    required this.entries,
    required this.defaultLanguage,
    this.declaredDefault,
    this.key,
  });

  /// Normalized language tag to text, in descriptor order.
  final Map<String, String> entries;

  /// The language this text falls back to: the declared `default`,
  /// or the descriptor document's default language.
  final String defaultLanguage;

  /// The language the descriptor itself declared, or `null` when it
  /// relies on the document default.
  final String? declaredDefault;

  /// The stable translation key of this text, or `null` when the descriptor
  /// names none. It identifies the text, not the node: two nodes MAY share
  /// one key and moving a node never orphans its translations, because the
  /// key embeds no path (`SPEC_.md` amendment 46).
  final String? key;

  @override
  String get defaultText => entries[defaultLanguage]!;

  @override
  String? get translationKey => key;

  @override
  String resolve({String? language, DescriptorTranslator? translator}) {
    // Steps 1 and 3 of `SPEC_.md` 46 address the host translator, and only
    // when the text carries a key and a rendering locale is known: a
    // wrapper without a key keeps the amendment-41 behavior of ignoring the
    // translator, and a locale-unaware reader keeps getting the plain
    // default-language text.
    final hostKey = key;
    if (translator != null && hostKey != null && language != null) {
      final forLocale = translator(hostKey, language);
      if (forLocale != null && forLocale.isNotEmpty) return forLocale;
    }
    if (language != null) {
      final exact = entries[normalizeLanguageTag(language)];
      if (exact != null) return exact;
      for (final candidate in lookupTags(language)) {
        final value = entries[candidate];
        if (value != null) return value;
      }
    }
    if (translator != null && hostKey != null && language != null) {
      final forDefault = translator(hostKey, defaultLanguage);
      if (forDefault != null && forDefault.isNotEmpty) return forDefault;
    }
    return entries[defaultLanguage]!;
  }

  @override
  String get form => 'localized';

  @override
  bool operator ==(Object other) =>
      other is LocalizedText &&
      other.declaredDefault == declaredDefault &&
      other.key == key &&
      _sameStringMap(other.entries, entries);

  @override
  int get hashCode => Object.hash(declaredDefault, defaultLanguage, key,
      entries.length, entries.values.join('\u0000'));

  @override
  String toString() => 'LocalizedText(default: $declaredDefault'
      '${key == null ? '' : ', key: $key'}, $entries)';
}

bool _sameStringMap(Map<String, String> a, Map<String, String> b) {
  if (a.length != b.length) return false;
  for (final entry in a.entries) {
    if (b[entry.key] != entry.value) return false;
  }
  return true;
}

/// The document default language a descriptor falls back to when it declares
/// none (`SPEC_.md` amendment 41).
const String defaultDescriptorLanguage = 'en';

/// The description a reader sees for one node.
///
/// The declared `description` [field] wins; otherwise the source [commentText]
/// supplies the description as default-language text that is never translated,
/// because translating it would mean rewriting the user's settings file
/// (`SPEC_.md` amendment 41 R6). Returns `null` when the node has neither.
String? resolveDescription({
  DescriptorText? field,
  String? commentText,
  String? language,
  DescriptorTranslator? translator,
}) {
  if (field != null) {
    return field.resolve(language: language, translator: translator);
  }
  return commentText;
}

/// Reads one `description` or `title` value, reporting every violation of
/// `SPEC_.md` amendments 41 and 46 as a diagnostic on [path].
///
/// Returns `null` when the value is absent. A value that is present but
/// malformed yields `null` after adding its issues, so the
/// caller never has to guess whether the field was wrong.
DescriptorText? readDescriptorText(
  Object? value, {
  required String path,
  required DescriptorTextIssue report,
  String defaultLanguage = defaultDescriptorLanguage,
}) {
  if (value == null) return null;
  if (value is String) return PlainText(value);
  if (value is! Map<String, Object?>) {
    report(path, 'must be a string or a { default, text, key } object', true);
    return null;
  }

  for (final key in value.keys) {
    if (!DescriptorGrammar.localizedTextKeys.contains(key)) {
      report('$path/$key',
          'Unknown key in localized text; recognized: default, text, key', false);
    }
  }

  final rawText = value['text'];
  if (rawText == null) {
    report(path, 'localized text requires a "text" map of language tag to string',
        false);
    return null;
  }
  if (rawText is! Map<String, Object?>) {
    report('$path/text', 'text must be a map of language tag to string', false);
    return null;
  }
  if (rawText.isEmpty) {
    report('$path/text', 'localized text must not be empty', false);
    return null;
  }

  final entries = <String, String>{};
  var malformed = false;
  rawText.forEach((tag, entry) {
    final normalized = normalizeLanguageTagOrNull(tag);
    if (normalized == null) {
      report('$path/text/$tag', '"$tag" is not a well-formed BCP-47 language tag',
          false);
      malformed = true;
      return;
    }
    if (entry is! String) {
      report('$path/text/$normalized', 'text for $normalized must be a string',
          false);
      malformed = true;
      return;
    }
    if (entry.isEmpty) {
      report('$path/text/$normalized', 'text for $normalized must not be empty',
          false);
      malformed = true;
      return;
    }
    if (entries.containsKey(normalized)) {
      report('$path/text/$tag', 'language $normalized is declared twice', false);
      malformed = true;
      return;
    }
    entries[normalized] = entry;
  });

  String? declaredDefault;
  final rawDefault = value['default'];
  if (rawDefault != null) {
    if (rawDefault is! String) {
      report('$path/default', 'default must be a language tag string', false);
      malformed = true;
    } else {
      declaredDefault = normalizeLanguageTagOrNull(rawDefault);
      if (declaredDefault == null) {
        report('$path/default', '"$rawDefault" is not a well-formed BCP-47 language tag',
            false);
        malformed = true;
      } else if (!entries.containsKey(declaredDefault)) {
        report('$path/default',
            'the default language $declaredDefault has no entry in text', false);
        malformed = true;
      }
    }
  }

  String? translationKey;
  final rawKey = value['key'];
  if (rawKey != null) {
    if (rawKey is! String) {
      report('$path/key', 'key must be a translation key string', false);
      malformed = true;
    } else if (rawKey.isEmpty) {
      report('$path/key', 'key must not be empty', false);
      malformed = true;
    } else {
      translationKey = rawKey;
    }
  }

  final resolvedDefault = declaredDefault ?? defaultLanguage;
  if (!malformed && !entries.containsKey(resolvedDefault)) {
    report(path,
        'localized text has no entry for the default language $resolvedDefault', false);
    malformed = true;
  }
  if (malformed) return null;
  return LocalizedText(
    entries: entries,
    defaultLanguage: resolvedDefault,
    declaredDefault: declaredDefault,
    key: translationKey,
  );
}

/// Normalizes [tag] to canonical BCP-47 form: `RU` → `ru`,
/// `zh-hans` → `zh-Hans`, `en-us` → `en-US`.
///
/// Throws [FormatException] for a malformed tag; use
/// [normalizeLanguageTagOrNull] where the failure must be reported instead.
String normalizeLanguageTag(String tag) {
  final normalized = normalizeLanguageTagOrNull(tag);
  if (normalized == null) {
    throw FormatException('"$tag" is not a well-formed BCP-47 language tag');
  }
  return normalized;
}

/// The canonical form of [tag], or `null` when [tag] is not a well-formed
/// BCP-47 language tag.
///
/// The grammar is the open standard of `SPEC_.md` amendment 43, not a
/// platform subset: a primary subtag is 2–3 letters or a syntactically
/// valid 5–8 letter subtag (`en`, `ru`, `yue`, `english`), then an
/// optional 4-letter script, an optional region (2 letters or 3 digits),
/// variants, singletons/extensions and the private-use block, case-normalized
/// per the standard. A lone `x` primary starts a privateuse tag.
String? normalizeLanguageTagOrNull(String tag) {
  if (tag.isEmpty) return null;
  final subtags = tag.split('-');
  if (subtags.any((part) => part.isEmpty)) return null;
  if (subtags.first.toLowerCase() == 'x') {
    // privateuse = "x" "-" 1*8alphanum *("-" 1*8alphanum):
    // a private-use tag on its own, e.g. `x-priv`.
    if (subtags.length < 2) return null;
    for (final rest in subtags.sublist(1)) {
      if (rest.length > 8 || !_isAlnum(rest)) return null;
    }
    return subtags.map((part) => part.toLowerCase()).join('-');
  }
  final primary = subtags.first;
  if (!_isAlpha(primary) || !_isPrimarySubtag(primary)) return null;
  final out = <String>[primary.toLowerCase()];
  var index = 1;
  // Optional script, then optional region.
  if (index < subtags.length && _isAlpha(subtags[index]) && subtags[index].length == 4) {
    out.add(_titleCase(subtags[index]));
    index++;
  }
  if (index < subtags.length && _regionForm(subtags[index])) {
    out.add(subtags[index].toUpperCase());
    index++;
  }
  while (index < subtags.length) {
    final part = subtags[index];
    if (part.length == 1 && _isAlnum(part)) {
      // A singleton introduces an extension or the private-use block and is
      // never a complete subtag on its own.
      if (index == subtags.length - 1) return null;
      if (part.toLowerCase() == 'x') {
        for (final rest in subtags.sublist(index + 1)) {
          if (rest.length > 8 || !_isAlnum(rest)) return null;
        }
        out
          ..add('x')
          ..addAll(subtags.sublist(index + 1).map((p) => p.toLowerCase()));
        return out.join('-');
      }
      final following = subtags[index + 1];
      if (following.length < 3 ||
          following.length > 8 ||
          !_isAlnum(following)) {
        return null;
      }
      out
        ..add(part.toLowerCase())
        ..add(following.toLowerCase());
      index += 2;
      continue;
    }
    final isVariant =
        _isAlnum(part) && part.length >= 5 && part.length <= 8;
    final isNumericVariant = RegExp(r'^[0-9][A-Za-z0-9]{3}$').hasMatch(part);
    if (isVariant || isNumericVariant) {
      out.add(part.toLowerCase());
      index++;
      continue;
    }
    return null;
  }
  return out.join('-');
}

/// The RFC 4647 lookup chain for [language]: the tag itself, then with trailing
/// subtags removed, so a reader asking for `ru-RU` finds an `ru` entry.
List<String> lookupTags(String language) {
  final normalized = normalizeLanguageTagOrNull(language);
  if (normalized == null) return const [];
  final parts = normalized.split('-');
  final out = <String>[];
  for (var length = parts.length; length >= 1; length--) {
    // A singleton subtag is an extension prefix: truncating before it would
    // produce a tag that means something else.
    if (parts[length - 1].length == 1) continue;
    out.add(parts.sublist(0, length).join('-'));
  }
  return out;
}

bool _isAlpha(String value) => RegExp(r'^[A-Za-z]+$').hasMatch(value);
bool _isAlnum(String value) => RegExp(r'^[A-Za-z0-9]+$').hasMatch(value);

/// Whether [primary] is a well-formed primary language subtag per
/// `SPEC_.md` amendment 43: 2–3 letters (the ISO 639 range, `en`, `yue`)
/// or a syntactically valid 5–8 letter registered-style subtag (`english`).
/// The RFC 5646 `4ALPHA` production is reserved for future use and names
/// no subtag, so this product refuses a four-letter primary rather than
/// accepting a tag nothing can ever mean.
bool _isPrimarySubtag(String primary) =>
    primary.length == 2 || primary.length == 3 ||
    (primary.length >= 5 && primary.length <= 8);

bool _regionForm(String value) =>
    (_isAlpha(value) && value.length == 2) || (RegExp(r'^[0-9]{3}$').hasMatch(value));
String _titleCase(String value) =>
    value.substring(0, 1).toUpperCase() + value.substring(1).toLowerCase();
