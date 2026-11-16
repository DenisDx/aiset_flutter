part of 'controller.dart';

// The controller's search engine over its CURRENT authorized
// snapshot plus the descriptor's localized text
// (`SPEC.md` amendment 15 "search", `SPEC_.md` amendment 42).
//
// The rows read ONLY what the principal may already see:
// keys, paths and stored values come from the
// [AisetSnapshot] the service projected for this principal
// (secret subtrees an unauthorized principal may not read are
// structurally absent from those trees), and
// titles/descriptions come from the descriptor, which carries no
// configured values. So a secret value cannot reach a row by any
// path, and the engine never asks the storage
// (`SPEC.md` SEC-01 at the controller surface).
//
// Matching is a case-insensitive substring over the fields of
// amendment 42: key, path, title, description, stored value
// text. The locale tiers are the amendment's: the CURRENT
// locale MUST match (always on), the descriptor's default language
// SHOULD match (always on), and every other language of a
// localized text MAY match when [AisetSearchLanguageMode.allLanguages]
// is enabled — the lookup chain is exactly the amendment's
// order.
//
// WHY the value trees and not the `Json5Document` CST: the
// snapshot's `document`/`sourceText` getters THROW
// `SECRET_ACCESS_DENIED` for any principal whose projection set
// `rawSourceVisible: false` — i.e. for exactly the principal
// the SEC-01 scan is about. The `storedTree`/`effectiveTree`
// value views are projected per subtree, carry placeholders
// explicitly (so a `${VAR}` token is searchable as itself),
// and remain readable for every principal the service let load
// the document.

/// Whether search also matches the descriptor text languages
/// outside the current-locale and default-language tiers
/// (`SPEC_.md` amendment 42: matching all available localized languages
/// MAY be implemented if it is not complex — here it is a flat
/// string walk).
enum AisetSearchLanguageMode {
  /// Match the current-locale (MUST) and descriptor-default
  /// (SHOULD) texts only.
  localeAndDefault('locale-and-default'),

  /// Additionally match every language entry of every localized
  /// `title`/`description` (the amendment's MAY tier).
  allLanguages('all-languages');

  const AisetSearchLanguageMode(this.label);

  /// The stable name used in documentation and diagnostics.
  final String label;
}

/// One searchable row of the document tree: a (pointer, tree
/// value, governing descriptor node) triple. The node was resolved
/// with the SAME governance the descriptor's `nodeAt` applies
/// (declared child, `additional_children` key, array item), so the
/// title/description tiers see exactly what the editor
/// would render.
class _SearchRow {
  const _SearchRow({required this.path, required this.value, required this.node});

  final String path;
  final Object? value;
  final DescriptorNode? node;

  /// The unescaped last pointer token; empty for the root.
  String get key {
    if (path.isEmpty) return '';
    final cut = path.lastIndexOf('/');
    return unescapePointerToken(path.substring(cut + 1));
  }
}

/// Runs one search over the authorized view: walks the given
/// tree in document order, keeps the rows matching [query], and
/// renders them as [AisetSearchHit]s.
///
/// [tree] is the authorized view to search (normally
/// [AisetSnapshot.storedTree]); [principal] is asked ONLY for the
/// documented secret-flag rule, never as a value source.
List<AisetSearchHit> _searchAuthorizedTree({
  required Object? tree,
  required CompiledDescriptor descriptor,
  required Principal principal,
  required String query,
  String? locale,
  DescriptorTranslator? translator,
  AisetSearchLanguageMode languageMode = AisetSearchLanguageMode.localeAndDefault,
}) {
  final needle = query.toLowerCase();
  if (needle.isEmpty) return const [];
  final rows = <_SearchRow>[];
  _descendRows(tree, '', descriptor, rows);
  final hits = <AisetSearchHit>[];
  for (final row in rows) {
    final hit = _matchRow(row, descriptor, principal, needle, locale, translator, languageMode);
    if (hit != null) hits.add(hit);
  }
  return hits;
}

/// Depth-first document-order walk. An undeclared position is
/// pruned with its subtree: the descriptor governs nothing there,
/// it has no label to search, and the editor renders it only through
/// the absent-keys view, never as a searchable setting.
void _descendRows(
  Object? value,
  String path,
  CompiledDescriptor descriptor,
  List<_SearchRow> out,
) {
  final node = descriptor.nodeAt(path);
  if (node == null && path.isNotEmpty) return;
  out.add(_SearchRow(path: path, value: value, node: node));
  if (value is Map) {
    value.forEach((key, child) {
      _descendRows(child, '$path/${_escapeToken(key)}', descriptor, out);
    });
  } else if (value is List) {
    for (var index = 0; index < value.length; index++) {
      _descendRows(value[index], '$path/$index', descriptor, out);
    }
  }
}

String _escapeToken(Object? key) {
  final text = '$key';
  return text.replaceAll('~', '~0').replaceAll('/', '~1');
}

/// The rendered stored value of a leaf: the value TEXT amendment 42
/// binds search to. Containers answer `null` (their scalar
/// descendants are rows of their own); a placeholder answers its
/// `${NAME}` source token — a token names a variable, never a resolved
/// value, which is what makes it safe to render for a principal
/// without `readSecret` (`SPEC.md` amendments 2 and 6, SEC-01).
String? _renderStoredValueText(Object? value) {
  if (isMissing(value)) return null;
  return switch (value) {
    null => 'null',
    final TemplateRef ref => ref.sourceText,
    final String text => '"$text"',
    final bool flag => flag ? 'true' : 'false',
    final Map<Object?, Object?> _ => null,
    final List<Object?> _ => null,
    _ => '$value',
  };
}

AisetSearchHit? _matchRow(
  _SearchRow row,
  CompiledDescriptor descriptor,
  Principal principal,
  String needle,
  String? locale,
  DescriptorTranslator? translator,
  AisetSearchLanguageMode languageMode,
) {
  final matched = <AisetSearchField>{};

  void probe(AisetSearchField field, String? haystack) {
    if (haystack != null && haystack.toLowerCase().contains(needle)) {
      matched.add(field);
    }
  }

  probe(AisetSearchField.path, row.path.isEmpty ? '<root>' : row.path);
  probe(AisetSearchField.key, row.key.isEmpty ? '<root>' : row.key);
  final node = row.node;
  if (node != null) {
    probe(AisetSearchField.title,
        _textHaystack(node.title, descriptor.defaultLanguage, locale, translator, languageMode));
    probe(AisetSearchField.description, _textHaystack(
        node.description, descriptor.defaultLanguage, locale, translator, languageMode));
  }
  final valueText = _renderStoredValueText(row.value);
  probe(AisetSearchField.value, valueText);
  if (matched.isEmpty) return null;

  return AisetSearchHit._(
    path: row.path,
    key: row.key,
    title: node?.title?.resolve(language: locale, translator: translator),
    description: node?.description?.resolve(language: locale, translator: translator),
    valueText: valueText,
    matchedOn: Set<AisetSearchField>.unmodifiable(matched),
    secret: _governsSecretRow(descriptor, row.path, principal),
  );
}

/// Whether the position is secret-governed for THIS principal.
///
/// A reader of secrets gets the honest per-node inherited flag —
/// the row then CARRIES the value (permitted) and
/// the flag tells the widget layer to render amendment 44's
/// mask. For every other principal, ANY secret on the prefix chain
/// or on the node itself means the value would not have been projected
/// into the tree this search walked — the same governing-node walk
/// `AisetService._authorized` applies. Pointers may still
/// surface for such rows (the accepted T2C-SECR-02 distinction: a
/// pointer is not a value); values may not, and for a hidden
/// subtree the projection removes the row itself.
bool _governsSecretRow(CompiledDescriptor descriptor, String path, Principal principal) {
  if (principal.has(AisetPermission.readSecret)) {
    return descriptor.nodeAt(path)?.secret ?? false;
  }
  for (final prefix in pointerPrefixes(path)) {
    final node = descriptor.nodeAt(prefix);
    if (node != null && node.secret) return true;
  }
  return false;
}

/// The title/description haystack: the current locale (MUST tier),
/// the descriptor default language (SHOULD tier), and every language
/// entry when the MAY tier is enabled. The host translator joins
/// the chain exactly where `SPEC_.md` amendment 46 puts it.
String? _textHaystack(
  DescriptorText? text,
  String defaultLanguage,
  String? locale,
  DescriptorTranslator? translator,
  AisetSearchLanguageMode mode,
) {
  if (text == null) return null;
  final parts = <String>[
    text.resolve(language: locale, translator: translator),
    if (locale != defaultLanguage)
      text.resolve(language: defaultLanguage, translator: translator),
  ];
  if (mode == AisetSearchLanguageMode.allLanguages && text is LocalizedText) {
    parts.addAll(text.entries.values);
  }
  return parts.join('\n');
}
