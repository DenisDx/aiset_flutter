part of 'merge.dart';

/// Who wins a merge conflict (`SPEC.md` amendment 7).
enum MergePreference {
  /// The base value survives every non-object conflict. The default.
  base('base'),

  /// The update value replaces the base on a conflict.
  update('update');

  const MergePreference(this.label);

  /// The name accepted on the wire.
  final String label;

  /// The mode named by [label], or `null` for an unknown name.
  static MergePreference? tryParse(String label) {
    for (final mode in MergePreference.values) {
      if (mode.label == label) return mode;
    }
    return null;
  }
}

/// How two arrays under the same key combine (`SPEC_.md` amendment 49 §49.2).
///
/// The mode is purely syntactic: it reads only the two values it is
/// given and never inspects a descriptor, so it cannot tell whether a node holds a
/// secret. Only an array↔array collision is the mode's to decide; every other
/// collision, and an array↔object or object↔array type mismatch, is settled by
/// [MergePreference] alone.
enum ArrayMergeMode {
  /// The whole array is taken from the side [MergePreference] selects and its
  /// elements are never combined. The default, and the only mode that ignores
  /// element structure, so it reproduces the behavior every current fixture pins.
  replace('replace'),

  /// The union of the two arrays by the §49.3 identity rule: an element is
  /// kept when at least one input has it, an element both inputs have is not
  /// duplicated, and the surviving copy of such a pair is the one
  /// [MergePreference] selects.
  both('both'),

  /// A homogeneous list is replaced and a list of objects is
  /// combined, which is what a real configuration needs: non-object elements
  /// (scalars, `null`, a [TemplateRef], a nested array) come from the update only,
  /// regardless of [MergePreference], and object elements union by the §49.3
  /// identity rule exactly as in [ArrayMergeMode.both].
  object('object');

  const ArrayMergeMode(this.label);

  /// The name accepted on the wire.
  final String label;

  /// The mode named by [label], or `null` for an unknown name.
  static ArrayMergeMode? tryParse(String label) {
    for (final mode in ArrayMergeMode.values) {
      if (mode.label == label) return mode;
    }
    return null;
  }
}

/// Merges [update] onto [base] and returns the result.
///
/// A conflict is any pair of values that are not both objects: a
/// scalar, a list, a null, or two different kinds. [preference] says whose
/// value the result keeps for it. Two objects are not a conflict:
/// they are merged key by key, recursively, in either mode.
///
/// [arrayMode] says what happens to two arrays under the same key; the
/// default [ArrayMergeMode.replace] keeps the whole-array behavior that
/// every current fixture pins.
///
/// The walk is driven by the [base] structure: keys the base has are visited
/// in the base's own order and keys only the update adds follow it, so a
/// merged document keeps the layout the base was written
/// in. Both inputs are left exactly as they were, and the
/// returned tree shares no mutable node with either of them, so a caller
/// may write through the result without touching a document
/// (`SPEC_.md` amendment 38: the baseline aliases base subtrees into its
/// result; see the library comment).
///
/// A placeholder ([TemplateRef]) is one opaque value: it is never
/// resolved, compared field by field, or merged into text.
/// [resolverMissing] is not a value at all, so it is not merged —
/// [merge] is defined on stored trees, where an absent field is
/// simply a key that is not there.
///
/// An unknown [preference] or [arrayMode] name is a `BAD_REQUEST`
/// ([AisetFailure]), the same rejection a malformed operation argument gets;
/// the baseline raises a bare `ValueError` here, which is why
/// the preference is normally passed as the enum.
Object? merge(
  Object? base,
  Object? update, {
  MergePreference preference = MergePreference.base,
  ArrayMergeMode arrayMode = ArrayMergeMode.replace,
}) =>
    _merge(base, update, preference, arrayMode);

/// Merges [update] onto [base], selecting the preference by [label].
///
/// The wire form of [merge] for a host that carries the preference as
/// text (an HTTP body, an AI proposal). Only `base` and `update`
/// are names this accepts, and only `replace`, `both` and `object`
/// are names [arrayMode] accepts.
Object? mergeLabeled(
  Object? base,
  Object? update, {
  String preference = 'base',
  String arrayMode = 'replace',
}) {
  final parsed = MergePreference.tryParse(preference);
  if (parsed == null) {
    throw MergePreferenceError(preference);
  }
  final parsedArrayMode = ArrayMergeMode.tryParse(arrayMode);
  if (parsedArrayMode == null) {
    throw MergePreferenceError(preference, arrayMode: arrayMode);
  }
  return _merge(base, update, parsed, parsedArrayMode);
}

Object? _merge(
  Object? base,
  Object? update,
  MergePreference prefer,
  ArrayMergeMode arrayMode,
) {
  final baseIsObject = isObjectValue(base);
  final updateIsObject = isObjectValue(update);
  if (baseIsObject && updateIsObject) {
    final left = (base! as Map<Object?, Object?>).cast<Object?, Object?>();
    final right = (update as Map<Object?, Object?>).cast<Object?, Object?>();
    final merged = <String, Object?>{};
    for (final entry in left.entries) {
      final key = entry.key! as String;
      merged[key] = mapHas(right, key)
          ? _merge(entry.value, right[key], prefer, arrayMode)
          : _copy(entry.value);
    }
    for (final entry in right.entries) {
      final key = entry.key! as String;
      if (!mapHas(left, key)) merged[key] = _copy(entry.value);
    }
    return merged;
  }
  if (baseIsObject != updateIsObject) {
    // A type mismatch is a conflict like any other: the winner is copied.
    return _copy(prefer == MergePreference.base ? base : update);
  }
  if (isArrayValue(base) && isArrayValue(update)) {
    if (arrayMode == ArrayMergeMode.replace) {
      return _copy(prefer == MergePreference.base ? base : update);
    }
    return _mergeArrays(
      base! as List<Object?>,
      update as List<Object?>,
      prefer,
      arrayMode,
    );
  }
  if (isArrayValue(base) || isArrayValue(update) || valuesDiffer(base, update)) {
    return _copy(prefer == MergePreference.base ? base : update);
  }
  return _copy(base);
}

/// Whether two stored SCALARS are different for the purposes of a
/// merge conflict (`SPEC.md` §7: on a scalar conflict `preference` decides).
///
/// Ratified adoption of aiset 0.1.1, which removed the baseline's weak
/// equality (Python `bool` is a subclass of `int`, so `True == 1`
/// there): under that equality a bool/int pair looked "equal" and
/// the preferred side was silently dropped. A type-distinct
/// numeric pair (`1` against `true`) is now a conflict like
/// any other and `preference` names the winner
/// (`SPEC_.md` "adopted engine semantics"; `SPEC.md` §7).
///
/// `1` against `1.0` IS a conflict: a pair that differs only in numeric
/// SPELLING is decided by `preference` like any other, so
/// `merge(1, 1.0, preference: update)` returns the `double` `1.0` and
/// `merge(1, 1.0, preference: base)` returns the `int` `1`
/// (`SPEC_.md` "Compatibility sync with aiset 0.1.1: adopted engine
/// semantics", decision C3, user option A of 2026-12-08 —
/// Python-0.1.1 parity). This is the retired weak equality REMOVED:
/// Python 0.1.1 `_merge` holds no equality test in this leaf branch at all
/// (`merge.py`: `return _copy(base if prefer == BASE_FIRST else update)`), so
/// the preferred side always wins, and the base representation no longer
/// survives an update preference. Two numerics of the same kind
/// that hold one value stay ONE value (no conflict, so the answer
/// is identical either way); an `int` against the same magnitude as a
/// `BigInt` or a whole `double` differs only in spelling, so it is a
/// conflict. `0.0` against `-0.0` is the one same-kind pair whose
/// `==` answer and textual spelling disagree, and it is treated as the
/// spelling pair it is.
///
/// The compatibility corpus cannot watch this rule: its leaf comparison is
/// representation-blind (`describeMismatch` compares with Dart `==`, so
/// `1 == 1.0`), and both `merge_int_vs_double_base` and
/// `merge_int_vs_double_update` pass under either reading. The behavior is
/// pinned by unit tests, and a future corpus-side check must compare
/// numeric representations explicitly (`SPEC_.md`, C3 verification
/// constraint).
///
/// Nested structures follow from the walk, not from this
/// predicate: [_merge] recurses into two objects key by key and reaches this
/// scalar answer at the leaf, so a
/// base `{"a": {"x": 1}}` against an update `{"a": {"x": true}}`
/// prefers at `x` exactly as a bare `1` vs `true`
/// pair would. Two containers of DIFFERENT kinds (object vs array,
/// scalar vs either) were already type conflicts the
/// walk hands to `preference` before this predicate is asked, and
/// it is never called with a map or a list.
///
/// This predicate is deliberately LOCAL to the conflict branch. The
/// shared [sameScalarValue]/[sameTreeValue] helpers feed changed-paths,
/// import diff and the secret pass, whose weak numeric equality is
/// pinned behavior of its own; it stays untouched.
bool valuesDiffer(Object? a, Object? b) {
  if (a is bool || b is bool) {
    // A bool is never equal to another kind, and two bools compare as
    // themselves: `true` vs `1` differs, `true` vs `true` does not.
    if (a is bool && b is bool) return a != b;
    return true;
  }
  if (a is TemplateRef || b is TemplateRef) {
    return !(a is TemplateRef && b is TemplateRef && a == b);
  }
  if (isMissing(a) || isMissing(b)) return !identical(a, b);
  if (_isNumeric(a) && _isNumeric(b)) {
    // Two numerics of DIFFERENT kinds are two spellings of possibly one
    // number, and under the ratified rule a spelling difference is a conflict:
    // `preference` names the winner and the winner's own representation is what
    // the result carries (`SPEC_.md`, decision C3; the reference's `_merge`
    // holds no equality test in this leaf branch). Two numerics of
    // the SAME kind are compared exactly within that kind, so
    // an unchanged integer (or `BigInt`) is still no conflict and
    // a fractional `double` keeps its ordinary answer.
    final sameKind = (a is int && b is int) ||
        (a is BigInt && b is BigInt) ||
        (a is double && b is double);
    if (!sameKind) return true;
    if (a is double && b is double && a == b) {
      // `0.0` and `-0.0` are equal to `==` while their spellings differ, and
      // the reference prefers for that pair too.
      return a.isNegative != b.isNegative;
    }
    return a != b;
  }
  // Every other scalar pair (`"1"` vs `1`, `"a"` vs `"b"`, `null` vs a
  // value) is its own conflict in either reading.
  return !sameScalarValue(a, b);
}

/// Whether [value] is one of the three numeric kinds the grammar
/// produces (`docs/grammars.md` §2.1) — never a `bool`, never a string.
///
/// Local on purpose: the merge library stays independent of the validator
/// layer it has no other reason to know.
bool _isNumeric(Object? value) =>
    value is int || value is BigInt || value is double;

/// The element-wise combination of two arrays under [mode]
/// (`SPEC_.md` 49 §49.2), in the §49.3 **partition** order: all scalar
/// (non-object) elements first, then all object elements. Within each group
/// the order is base-then-unique-update — that group's base elements in
/// base order, then each update element of the same group that is identical
/// to no element already in the group, appended in update order — so
/// `[1, 2]` + `[1, 3]` and `[1, 2]` + `[3, 1]` both give `[1, 2, 3]`. A
/// shared element therefore appends nothing, and its surviving copy is the
/// side [prefer] names; that choice is observable because identical is not the
/// same value (`1` and `"1"` are identical). A repeat inside the base is base
/// data and stays as it stands; a repeat inside the update never appends twice.
///
/// Membership is tested inside the element's own group and never across
/// the two, which loses nothing: no scalar, `null`, [TemplateRef]
/// or nested array is ever identical to an object under §49.3, so grouping
/// changes the order and never the union.
///
/// `object`: the same pass with two changes of eligibility. Only an
/// object element takes part in the union, and an update element that is not
/// eligible for it (a scalar, `null`, a [TemplateRef], a nested array) comes
/// from the update alone, as it stands, regardless of [prefer]. So the base's
/// non-objects are dropped before its group is built, and the update's
/// scalars stand at the front of the result while its objects join
/// the base's in the object group.
///
/// Every element is deep-copied, so the result aliases neither input
/// (`SPEC_.md` 38).
List<Object?> _mergeArrays(
  List<Object?> base,
  List<Object?> update,
  MergePreference prefer,
  ArrayMergeMode mode,
) {
  final scalars = <Object?>[];
  final objects = <Object?>[];
  for (final element in base) {
    if (!_arrayElementEligible(element, mode)) continue;
    (isObjectValue(element) ? objects : scalars).add(_copy(element));
  }
  for (final element in update) {
    final group = isObjectValue(element) ? objects : scalars;
    if (!_arrayElementEligible(element, mode)) {
      // `object` and a non-object: the update's own list is
      // the answer for that element, repeats included, and [prefer]
      // says nothing about it.
      group.add(_copy(element));
      continue;
    }
    final match = _firstIdentical(group, element);
    if (match == null) {
      group.add(_copy(element));
    } else if (prefer == MergePreference.update) {
      group[match] = _copy(element);
    }
  }
  return <Object?>[...scalars, ...objects];
}

/// Whether [element] takes part in the union of [mode]:
/// `object` unions only objects, every other mode
/// unions every element.
bool _arrayElementEligible(Object? element, ArrayMergeMode mode) =>
    mode != ArrayMergeMode.object || isObjectValue(element);

/// The index of the first element of [seen] that is identical to
/// [element] by the §49.3 rule, or `null` when there is none.
int? _firstIdentical(List<Object?> seen, Object? element) {
  for (var i = 0; i < seen.length; i++) {
    if (_identicalForMerge(seen[i], element)) return i;
  }
  return null;
}

/// Whether two array elements are the same value for the array merge, by the
/// canonical-key rule of `SPEC_.md` 49 §49.3.
///
/// This is deliberately a separate relation from
/// [sameScalarValue]/[sameTreeValue], which pin the baseline's Python equality:
/// the array-merge key collapses `1`, `1.0`, `true` and `"1"` into one
/// class and compares arrays by membership rather than by position, and
/// §49.3 forbids reusing or changing the baseline helpers for it.
/// Being an equivalence relation is what makes `both`/`object`
/// order-independent.
bool _identicalForMerge(Object? a, Object? b) {
  if (isMissing(a) || isMissing(b)) return identical(a, b);
  // `null` and a placeholder are not in the key space: each is identical only
  // to itself, and a placeholder is never compared field by field beyond its
  // own equality (`SPEC.md` amendment 7).
  if (a == null || b == null) return a == null && b == null;
  if (a is TemplateRef || b is TemplateRef) {
    return a is TemplateRef && b is TemplateRef && a == b;
  }
  if (a is Map || b is Map || a is List || b is List) {
    if (a is Map || b is Map) {
      if (a is! Map || b is! Map) return false;
      if (a.length != b.length) return false;
      for (final entry in a.entries) {
        if (!b.containsKey(entry.key)) return false;
        if (!_identicalForMerge(entry.value, b[entry.key])) return false;
      }
      return true;
    }
    // Arrays as elements are identical by membership, not position:
    // every element of each has some identical element in the other. Counts are
    // not compared, so `[1, 1]` and `[1]` are identical.
    if (a is! List || b is! List) return false;
    for (final element in a) {
      if (!_containsIdentical(b, element)) return false;
    }
    for (final element in b) {
      if (!_containsIdentical(a, element)) return false;
    }
    return true;
  }
  return _mergeIdentityKey(a) == _mergeIdentityKey(b);
}

/// Whether [candidates] holds some element identical to [element] by
/// the §49.3 rule.
bool _containsIdentical(List<Object?> candidates, Object? element) {
  for (final candidate in candidates) {
    if (_identicalForMerge(candidate, element)) return true;
  }
  return false;
}

/// The canonical string key of a scalar, per `SPEC_.md` 49 §49.3. Two scalars
/// are identical for the array merge exactly when their keys are equal.
///
/// `null` and [TemplateRef] have no key: `_identicalForMerge` answers those
/// before calling this. A [Map] or [List] is compared structurally rather
/// than through a key, and reaches this only if a caller widened the
/// relation.
String _mergeIdentityKey(Object? value) => switch (value) {
      // `true` is `1` here (user 2026-11-19), though
      // [sameScalarValue] keeps the baseline's separate handling of it.
      final bool flag => flag ? '1' : '0',
      // An exact integer keeps its own decimal form; converting
      // it through a `double` would round past the safe range
      // (`SPEC.md` amendment 25).
      final int number => '$number',
      final BigInt number => '$number',
      final double number => _doubleIdentityKey(number),
      final String text => text,
      _ => '$value',
    };

/// The key of a `double`: the integer decimal form when it is an integer the
/// interoperable range holds exactly, and otherwise the shortest round-trip
/// rendering with a forced trailing `.0` stripped.
///
/// The strip is required and must be done here: `1.0.toString()` is `"1.0"`,
/// not `"1"` (verified on the VM that runs these tests), so leaving the value to
/// `toString()` would split `1` and `1.0` into different classes.
String _doubleIdentityKey(double value) {
  if (value == value.truncateToDouble() &&
      value.abs() <= _maxExactMergeKey) {
    return '${value.toInt()}';
  }
  final text = value.toString();
  return text.endsWith('.0') ? text.substring(0, text.length - 2) : text;
}

/// The safe-integer bound of `SPEC.md` amendment 25, written as the
/// `double` the §49.3 range test compares against.
///
/// The validator and the descriptor each publish their own
/// `maxExactInt`; importing either from here would
/// couple the merge library to a layer it does not otherwise know, and a
/// `BigInt` bound would have to be compared through a lossy conversion for
/// exactly the values this rule is about.
const double _maxExactMergeKey = 9007199254740991.0;

/// An independent deep copy of a stored subtree.
Object? _copy(Object? value) => mutableCopy(value);

/// The refusal of an unknown merge argument name.
///
/// The merge library is deliberately independent of the
/// error-code library (a host may use it alone), so this carries the same
/// stable `BAD_REQUEST` code the pipeline
/// reports for a malformed operation argument
/// (`SPEC_.md` 38: the executed baseline raises a bare
/// `ValueError` with no code at all here).
final class MergePreferenceError implements Exception {
  /// Creates the refusal for the rejected [preference] name, or for the
  /// rejected [arrayMode] name when the array-merge mode is what was
  /// refused.
  MergePreferenceError(this.preference, {this.arrayMode});

  /// The rejected preference name.
  final String preference;

  /// The rejected array-merge name, or `null` when [preference] was refused.
  final String? arrayMode;

  /// The stable error code.
  String get code => 'BAD_REQUEST';

  /// The short reason, in the baseline's own wording for a rejected
  /// preference.
  String get message => arrayMode == null
      ? 'prefer must be one of ("base", "update"), got \'$preference\''
      : 'arrayMode must be one of ("replace", "both", "object"), '
          'got \'$arrayMode\'';

  @override
  String toString() => 'MergePreferenceError: $message';
}

/// Read-only views of a merge result, for hosts that must not write through it.
///
/// [mergeAsViews] returns the same data as [merge] wrapped in unmodifiable
/// views; a host that wants to keep editing the result uses
/// [merge].
Object? mergeAsViews(
  Object? base,
  Object? update, {
  MergePreference preference = MergePreference.base,
  ArrayMergeMode arrayMode = ArrayMergeMode.replace,
}) =>
    immutableTree(_merge(base, update, preference, arrayMode));

/// Whether [value] is unchanged from [before], structurally.
///
/// The pipeline uses this to prove that an operation batch or a
/// rejected write left the stored tree exactly as it was; a
/// reference-equality check would not say anything about a tree
/// rebuilt from the same text.
bool treeUnchanged(Object? before, Object? after) => sameTreeValue(before, after);
