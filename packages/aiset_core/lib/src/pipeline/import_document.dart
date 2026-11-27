part of 'pipeline.dart';

/// Which document the Import merge makes the `base` of the
/// amendment-49 Layer-1 merge (`SPEC_.md` amendment 49 §49.5).
///
/// This is the direction knob only: it never changes what
/// [MergePreference] and [ArrayMergeMode] decide, it changes which of the two
/// inputs they are deciding about.
enum LoadPreference {
  /// The stored document is `base` and the incoming source is layered on it as
  /// the `update`, so the import wins a scalar conflict under
  /// [MergePreference.update] and the stored layout is kept. The default.
  loaded('loaded'),

  /// The inversion: the incoming source is the `base` and the stored tree is
  /// the `update` layered on it, so an existing value wins under the default
  /// [MergePreference.base] and the incoming layout is kept.
  existing('existing');

  const LoadPreference(this.label);

  /// The name accepted on the wire.
  final String label;

  /// The mode named by [label], or `null` for an unknown name.
  static LoadPreference? tryParse(String label) {
    for (final mode in LoadPreference.values) {
      if (mode.label == label) return mode;
    }
    return null;
  }
}

/// The pointers an Import decided about, split by outcome.
///
/// Pointers are the whole payload: the diff is what the user is
/// asked to confirm before an import overwrites their document
/// (`SPEC.md` amendment 12), and the values compared may be secrets
/// (`SPEC.md` amendment 26, SEC-01). Entries are JSON Pointer texts
/// (`/a`, `/list`, `/list/0`); the document root itself is
/// reported as `/`.
///
/// The three lists are unmodifiable, disjoint and sorted.
final class AisetImportDiff {
  /// Creates a diff summary.
  AisetImportDiff({
    List<String> added = const [],
    List<String> changed = const [],
    List<String> removed = const [],
  })  : added = List<String>.unmodifiable(added),
        changed = List<String>.unmodifiable(changed),
        removed = List<String>.unmodifiable(removed);

  /// The empty diff: nothing was decided.
  static final AisetImportDiff empty = AisetImportDiff();

  /// Pointers the candidate has and the stored document does not.
  final List<String> added;

  /// Pointers both have with different values.
  final List<String> changed;

  /// Pointers the stored document has and the candidate does not.
  ///
  /// The Layer-1 merge never deletes a key, so this is empty for a merge
  /// outcome; it is part of the shape because amendment 12's
  /// whole-document replacement — the distinct, already-warned import mode —
  /// is reported through this same diff.
  final List<String> removed;

  /// Whether nothing at all changed.
  bool get isEmpty => added.isEmpty && changed.isEmpty && removed.isEmpty;

  /// The transport-neutral envelope; pointers only.
  Map<String, Object?> toMap() => {
        'added': added,
        'changed': changed,
        'removed': removed,
      };

  @override
  String toString() =>
      'AisetImportDiff(added: ${added.length}, changed: ${changed.length}, '
      'removed: ${removed.length})';
}

/// What one [AisetService.importDocument] call ended with: the validation
/// outcome, the merged candidate, its diff and the commit result.
///
/// Like every other pipeline answer a refusal is a value: [failure] carries
/// the stable code and [stored] says whether the document changed.
final class AisetImportResult {
  /// Creates an Import answer.
  AisetImportResult({
    required this.document,
    required this.validation,
    required this.stored,
    required this.diff,
    this.candidateText,
    this.write,
    this.failure,
  });

  /// The registered document id.
  final String document;

  /// The outcome of validating the incoming source text against the
  /// descriptor, or `null` when the call never got that far (an unknown
  /// document id, a principal without the permission it needs).
  final AisetValidationResult? validation;

  /// The merged candidate source text, or `null` when no candidate was
  /// produced. It is what the caller's principal may see, i.e. the SEC-01
  /// projection of the exact bytes the pipeline commits.
  final String? candidateText;

  /// The pointers the Import added, changed and removed. Pointers only, never
  /// values.
  final AisetImportDiff diff;

  /// Whether the document was stored: `true` only for a committed
  /// import.
  final bool stored;

  /// The write result of the commit, or `null` when the pipeline did not
  /// commit — a dry run, a failed validation, or any refusal.
  final AisetWriteResult? write;

  /// Why nothing was stored: a caller error (`NOT_FOUND`, `FORBIDDEN`), a
  /// `VALIDATION_ERROR`/`PARSE_ERROR` refusal, or the failure of the commit
  /// itself. `null` for a stored write.
  final AisetFailure? failure;

  /// The transport-neutral envelope. It carries codes, issue paths and
  /// pointers — never a configured value.
  Map<String, Object?> toMap() => {
        'document': document,
        'stored': stored,
        'candidate': candidateText != null,
        'diff': diff.toMap(),
        if (validation != null)
          'validation': {
            'valid': validation!.valid,
            'issues': [for (final issue in validation!.issues) issue.toMap()],
          },
        if (failure != null) 'failure': failure!.code,
        if (write != null)
          'write': {
            'revision': write!.revision,
            'application': write!.applicationState?.label,
          },
      };

  @override
  String toString() =>
      'AisetImportResult($document, stored: $stored, $diff'
      '${failure == null ? '' : ', failure: ${failure!.code}'})';
}

// -- the Import candidate's own helpers --------------------------------------

/// The deepest pointer level an [AisetImportDiff] reports: the document
/// children and one more level, so an added object shows its own keys but not
/// the whole subtree under them.
const int _importDiffDepth = 2;

/// The pointers of [tree] up to [_importDiffDepth] levels deep,
/// the root excluded, as pointer text → value.
Map<String, Object?> _importPointers(Object? tree) {
  final out = <String, Object?>{};
  void walk(String prefix, Object? value, int depth) {
    if (isObjectValue(value)) {
      for (final entry in (value! as Map<Object?, Object?>).entries) {
        if (entry.key is! String) continue;
        final pointer = '$prefix/${escapeToken(entry.key! as String)}';
        out[pointer] = entry.value;
        if (depth < _importDiffDepth) walk(pointer, entry.value, depth + 1);
      }
    } else if (isArrayValue(value)) {
      final items = value! as List<Object?>;
      for (var i = 0; i < items.length; i++) {
        final pointer = '$prefix/$i';
        out[pointer] = items[i];
        if (depth < _importDiffDepth) walk(pointer, items[i], depth + 1);
      }
    }
  }

  walk('', tree, 1);
  return out;
}

/// The diff between the stored tree [current] and the merged
/// candidate [result], compared by [_importPointers].
///
/// Value equality is [sameTreeValue], so a subtree the merge
/// copied unchanged is not reported as changed even though the
/// candidate is a fresh tree (amendment 38).
AisetImportDiff _importDiffOf({required Object? current, required Object? result}) {
  final before = _importPointers(current);
  final after = _importPointers(result);
  final added = <String>[];
  final changed = <String>[];
  final removed = <String>[];
  for (final entry in after.entries) {
    if (!before.containsKey(entry.key)) {
      added.add(entry.key);
    } else if (!sameTreeValue(before[entry.key], entry.value)) {
      changed.add(entry.key);
    }
  }
  for (final pointer in before.keys) {
    if (!after.containsKey(pointer)) removed.add(pointer);
  }
  added.sort();
  changed.sort();
  removed.sort();
  return AisetImportDiff(added: added, changed: changed, removed: removed);
}

/// The top-level pointer of every key of the merged tree [value]:
/// what an Import's change paths are, because the candidate is a
/// whole-document write (`SPEC.md` amendment 12).
///
/// A tree that is not an object has no answerable key, so the list is
/// empty and the apply policy falls back to `restart`.
List<String> _importChangedPaths(Object? value) {
  if (!isObjectValue(value)) return const [];
  final keys = (value! as Map<Object?, Object?>).keys.whereType<String>().toList()..sort();
  return [for (final key in keys) '/${escapeToken(key)}'];
}

/// The JSON5 source text of the whole stored tree [value].
///
/// This is the Import candidate's serialization, and a *fresh* rendering
/// rather than a source-preserving edit: it carries no comment and no original
/// layout, which is what `SPEC.md` amendment 12's "Import replaces the whole
/// document" write produces. No other pipeline path calls it — the operation
/// batches keep the source-preserving splices.
///
/// The tree is what [Json5Document.storedValue] yields:
/// maps, lists, `String`, `int`/`BigInt`/`double`, `bool`, `null` and
/// [TemplateRef]. A placeholder is written back in its `${name}` /
/// `${name:-default}` form, because re-serializing it as a plain string
/// would silently turn a variable into a literal.
/// A non-finite double and a value outside that grammar have no
/// stored form and are refused with `INTERNAL_ERROR` rather than
/// written as text the parser would reject.
String _encodeStoredTree(Object? value) {
  final buffer = StringBuffer();
  _writeStoredValue(buffer, value, 0);
  return buffer.toString();
}

void _writeStoredValue(StringBuffer buffer, Object? value, int depth) {
  final indent = '\n${'  ' * depth}';
  switch (value) {
    case null:
      buffer.write('null');
    case final TemplateRef ref:
      buffer.write(ref.sourceText);
    case final bool flag:
      buffer.write(flag ? 'true' : 'false');
    case final int number:
      buffer.write('$number');
    case final BigInt number:
      buffer.write('$number');
    case final double number:
      if (!number.isFinite) {
        throw AisetFailure(
          AisetErrorCode.internalError,
          'The merged candidate holds a non-finite number, which has no stored form',
        );
      }
      buffer.write(number == number.roundToDouble() && number.abs() < 1e15
          ? number.toInt().toString()
          : '$number');
    case final String text:
      buffer.write(_encodeJson5String(text));
    case final Map<Object?, Object?> map:
      final entries = [for (final entry in map.entries) if (entry.key is String) entry];
      if (entries.isEmpty) {
        buffer.write('{}');
        return;
      }
      buffer.write('{');
      for (final entry in entries) {
        buffer
          ..write('$indent  ')
          ..write(_encodeJson5Key(entry.key! as String))
          ..write(': ');
        _writeStoredValue(buffer, entry.value, depth + 1);
        buffer.write(',');
      }
      buffer.write('\n${'  ' * depth}}');
    case final List<Object?> items:
      if (items.isEmpty) {
        buffer.write('[]');
        return;
      }
      buffer.write('[');
      for (final item in items) {
        buffer.write('$indent  ');
        _writeStoredValue(buffer, item, depth + 1);
        buffer.write(',');
      }
      buffer.write('\n${'  ' * depth}]');
    default:
      throw AisetFailure(
        AisetErrorCode.internalError,
        'The merged candidate holds a value with no stored form: ${value.runtimeType}',
      );
  }
}

// -- amendment 49 Layer 2: secret preservation on a merged import --------------

/// The ONE secrecy question Layer 2 answers with, and where it is answered.
///
/// [governingNode] is the service's [_governingNode] — the declared node,
/// else the parent's governance — which is the same resolution the SEC-01 read
/// surfaces, the candidate-text projection and the Export omission use. Layer
/// 2 therefore cannot call a node secret that another surface calls open, or
/// the reverse, and it never needs a secrecy rule of its own
/// (`SPEC_.md` 49 §49.4: the pass "is computed from the descriptor already
/// loaded for the document being merged").
typedef _SecretGovernance = DescriptorNode? Function(String pointer);

/// Whether the LOCAL value at [pointer] holds a secret
/// value at or below itself.
///
/// A node whose own declaration is secret contributes a secret value when it
/// is PRESENT at all — amendment 2: an explicit `null` is a value, and an
/// empty object under a secret node is still the secret subtree the import
/// may not touch. An open node contributes one only when some descendant the
/// descriptor makes secret is present, so a local element that
/// merely COULD carry a secret does not get re-asserted for nothing.
///
/// A placeholder is data here and never resolved: the
/// stored tree keeps it as a [TemplateRef] (`SPEC.md` amendment 3 write rule 5).
bool _localHoldsSecret(String pointer, Object? value, _SecretGovernance governingNode) {
  if (isMissing(value)) return false;
  if (governingNode(pointer)?.secret ?? false) return true;
  if (isObjectValue(value)) {
    final map = (value! as Map<Object?, Object?>).cast<Object?, Object?>();
    for (final entry in map.entries) {
      final key = entry.key! as String;
      if (_localHoldsSecret('$pointer/${escapeToken(key)}', entry.value, governingNode)) {
        return true;
      }
    }
    return false;
  }
  if (isArrayValue(value)) {
    final items = value! as List<Object?>;
    for (var index = 0; index < items.length; index++) {
      if (_localHoldsSecret('$pointer/$index', items[index], governingNode)) return true;
    }
  }
  return false;
}

/// Layer 2 of `SPEC_.md` amendment 49 §49.4: re-assert the existing local
/// secrets into a Layer-1 merge result.
///
/// One pass over the merged tree [merged], walked in parallel
/// with the pre-import stored tree [local] (neither input is mutated and the
/// result aliases neither, as amendment 38 requires of a merge result; every
/// kept local value is deep-copied):
///
/// * a secret node the local document HAS is replaced by the local
///   subtree, so an `update`-preference overwrite is undone and — because the
///   subtree is taken whole — nothing is ever deep-merged into a protected
///   secret;
/// * a secret node the local document does NOT have keeps the merged value,
///   which is the imported one: preservation protects an existing local
///   secret and never blocks a fresh secret arriving through a legitimate
///   import;
/// * a secret sitting at a position the merged value can no longer
///   host — the array or object that carried it was replaced by a
///   different shape — keeps the local subtree at that position,
///   which is the only reading under which the secret survives at all;
/// * an open node is descended, so a non-secret value the import changed is
///   never touched by this pass;
/// * an open ARRAY re-asserts every local element that holds a secret value
///   through the Layer-1 primitive itself: `merge(merged, localSecrets,
///   preference: update, arrayMode: both)` unions them by the §49.3 identity
///   rule, so a local secret element an element-wise union dropped (an
///   `object`-mode non-object, an `update`-preference overwrite) survives, the
///   LOCAL copy of a matched pair wins (the representation-level
///   difference §49.3 does not see is the local secret value), an
///   unmatched imported secret element is still imported, and
///   the survivor order is the §49.3 partition order rather than one this pass
///   invents.
///
/// Provenance note. The merged tree alone does not say which element
/// came from where, and it does not have to: the §49.3 identity relation
/// is exactly the Layer-1 notion of "this element survived", so re-asserting the
/// LOCAL secret elements through the same union is decidable, and the
/// case §49.4 asks about — the local array carried a secret element the
/// result does not hold identically — is detected by that
/// relation and repaired by the injection above. What the pass
/// deliberately does NOT do is merge a local secret INTO an
/// imported element it merely resembles: §49.3 calls them different
/// elements, and §49.4's fresh-import rule then keeps the imported
/// one next to the surviving local one. An `object`-mode secret-bearing NON-object
/// local element is the visible consequence: it survives by side of the
/// import's version of it, which is what "an existing local secret
/// value is kept" requires when the two values are not the same element.
///
/// The pass never reads a value it may not read: the
/// service requires [AisetPermission.readSecret] before calling it, and it only
/// ever moves values between trees that stay inside the pipeline. No
/// pointer, count or message leaves the document.
Object? _preserveLocalSecrets({
  required Object? local,
  required Object? merged,
  required _SecretGovernance governingNode,
}) {
  Object? walk(Object? localValue, bool localHas, Object? mergedValue, String pointer) {
    if (localHas) {
      if (governingNode(pointer)?.secret ?? false) {
        // The whole local subtree, not a merge into it (§49.4).
        return mutableCopy(localValue);
      }
      if (_shapeDropsSecret(pointer, localValue, mergedValue, governingNode)) {
        return mutableCopy(localValue);
      }
    }
    if (isObjectValue(mergedValue)) {
      final mergedMap = (mergedValue! as Map<Object?, Object?>).cast<Object?, Object?>();
      final Map<Object?, Object?>? localMap =
          localHas && isObjectValue(localValue) ? localValue! as Map<Object?, Object?> : null;
      final out = <String, Object?>{};
      for (final entry in mergedMap.entries) {
        final key = entry.key! as String;
        final has = localMap != null && mapHas(localMap, key);
        out[key] = walk(
          has ? localMap[key] : null,
          has,
          entry.value,
          '$pointer/${escapeToken(key)}',
        );
      }
      return out;
    }
    if (isArrayValue(mergedValue)) {
      final mergedList = mergedValue! as List<Object?>;
      if (!localHas || !isArrayValue(localValue)) {
        // The local document holds no array here, so it holds no local
        // secret element to keep: every element is the
        // import's own, and a secret among them is a fresh one.
        return mergedList;
      }
      final localList = localValue! as List<Object?>;
      final localSecrets = <Object?>[
        for (var index = 0; index < localList.length; index++)
          if (_localHoldsSecret('$pointer/$index', localList[index], governingNode))
            localList[index],
      ];
      if (localSecrets.isEmpty) return mergedList;
      return merge(mergedList, localSecrets,
          preference: MergePreference.update, arrayMode: ArrayMergeMode.both);
    }
    return mergedValue;
  }

  return walk(local, true, merged, '');
}

/// Whether the merged value at [pointer] can no longer host a local secret the
/// local value at the same pointer holds: the two are different shapes (an
/// object against anything else, an array against anything else, or two
/// scalars of different kinds), and the local one carries secret
/// content down its subtree.
///
/// The Layer-1 walk settles a shape collision with
/// [MergePreference] and says nothing about secrets, so a
/// scalar-instead-of-container result silently drops the
/// container's secret subtree. This is the case the pass cannot repair by
/// splicing a value into a shape that is not there, so it keeps the local
/// subtree whole.
bool _shapeDropsSecret(
  String pointer,
  Object? localValue,
  Object? mergedValue,
  _SecretGovernance governingNode,
) {
  final sameShape = isObjectValue(localValue) == isObjectValue(mergedValue) &&
      isArrayValue(localValue) == isArrayValue(mergedValue);
  if (sameShape || isMissing(localValue)) return false;
  return _localHoldsSecret(pointer, localValue, governingNode);
}

/// Quotes [text] as a JSON5 double-quoted string: `"` and `\`
/// escaped, control characters as `\x`/`\uXXXX`, everything
/// else — including a `${` sequence — carried as written, since it is
/// text inside a string and not a placeholder.
String _encodeJson5String(String text) {
  final out = StringBuffer('"');
  for (final unit in text.codeUnits) {
    switch (unit) {
      case 0x22:
        out.write(r'\"');
      case 0x5C:
        out.write(r'\\');
      case 0x08:
        out.write(r'\b');
      case 0x09:
        out.write(r'\t');
      case 0x0A:
        out.write(r'\n');
      case 0x0B:
        out.write(r'\v');
      case 0x0C:
        out.write(r'\f');
      case 0x0D:
        out.write(r'\r');
      default:
        if (unit < 0x20) {
          out.write('\\u${unit.toRadixString(16).padLeft(4, '0')}');
        } else {
          out.writeCharCode(unit);
        }
    }
  }
  return (out..write('"')).toString();
}

/// Writes object key [key] unquoted when it is a plain JSON5 identifier and
/// quoted otherwise.
///
/// The identifier test is deliberately the conservative ASCII
/// subset (`_`/`$`/letters/digits, not starting with a digit): a non-ASCII
/// key is quoted, which the parser accepts for any text.
String _encodeJson5Key(String key) {
  if (key.isEmpty) return '""';
  final start = key.codeUnitAt(0);
  bool identifierStart(int unit) =>
      (unit >= 0x61 && unit <= 0x7A) || (unit >= 0x41 && unit <= 0x5A) || unit == 0x5F || unit == 0x24;
  if (!identifierStart(start)) return _encodeJson5String(key);
  for (final unit in key.codeUnits.skip(1)) {
    final part = identifierStart(unit) || (unit >= 0x30 && unit <= 0x39);
    if (!part) return _encodeJson5String(key);
  }
  return key;
}
