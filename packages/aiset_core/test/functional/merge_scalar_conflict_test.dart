/// The ratified scalar-conflict equality of the merge (`SPEC.md` §7,
/// `SPEC_.md` "Compatibility sync with aiset 0.1.1: adopted engine
/// semantics", decision C3/D-6): a TYPE-distinct numeric pair is a
/// conflict, and `preference` decides it.
///
/// The retired reading was the baseline's weak equality
/// (`bool` is a subclass of `int` in Python, so `True == 1`): the merge
/// treated `1` and `true` as one value and silently dropped whichever
/// side `preference` named. aiset 0.1.1 removed that branch, this
/// product adopts the removal, and the
/// corpus case `merge_bool_vs_int_update` is the executed side of the same
/// pin.
///
/// What did NOT move: `1` and `1.0` stay one value under this product's
/// retained Dart numeric equality (Python 0.1.1 `_merge` has no equality
/// test in this leaf branch and would return the preferred side, so this is a
/// known engine divergence pending a product decision — `SPEC_.md`
/// "adopted engine semantics", C3 — and the base representation survives),
/// and the shared `sameScalarValue`/`sameTreeValue` helpers
/// — which feed changed-paths, the import diff and the secret
/// pass — keep their behavior untouched. The fix is local to the
/// conflict branch of `_merge`.
///
/// Nested structures follow from the WALK rather than from any new equality:
/// two objects recurse key by key and reach the scalar answer at the leaf,
/// so `{"a": 1}` against `{"a": true}` prefers at `a`. Two arrays are
/// NOT scalars: under `replace` (the default) the whole array is the
/// preferred side's, exactly as before, so a `[1]` vs `[true]`
/// pair prefers as arrays always did. A list against a scalar was
/// already a type conflict handed to `preference`.
///
/// Pure unit tests on the public merge API: hermetic, no fixture, no
/// baseline, no `AISET_PYTHON_BASELINE`.
library;

import 'package:aiset_core/aiset_core.dart';
import 'package:test/test.dart';

void main() {
  Object? merged(Object? base, Object? update, MergePreference preference) =>
      merge(base, update, preference: preference);

  group('a bool/int pair is a conflict and preference decides', () {
    test('int base against bool update', () {
      expect(merged(1, true, MergePreference.base), equals(1));
      expect(merged(1, true, MergePreference.update), equals(true),
          reason: 'the retired weak equality returned the BASE side (1) '
              'here because `true == 1` looked like no conflict');
    });

    test('bool base against int update', () {
      expect(merged(true, 1, MergePreference.base), equals(true));
      expect(merged(true, 1, MergePreference.update), equals(1),
          reason: 'the retired weak equality returned the BASE side (true) '
              'for the update preference too');
    });

    test('both spellings of falsy agree the same way', () {
      expect(merged(0, false, MergePreference.update), equals(false));
      expect(merged(false, 0, MergePreference.update), equals(0));
      expect(merged(0, false, MergePreference.base), equals(0));
    });
  });

  group('what stays equal', () {
    test('1 and 1.0 are one value: no conflict, the base spelling survives', () {
      expect(merged(1, 1.0, MergePreference.base), equals(1));
      expect(merged(1, 1.0, MergePreference.update), equals(1),
          reason: 'an equal pair is not a conflict, so preference names no '
              'winner — this is the retained Dart numeric equality; Python '
              '0.1.1 would return the preferred side (1.0), a divergence '
              'pending a product decision');
      expect(merged(1.0, 1, MergePreference.update), equals(1.0));
    });

    test('two identical bools are one value', () {
      expect(merged(true, true, MergePreference.update), isTrue);
      expect(merged(false, false, MergePreference.base), isFalse);
    });

    test('the ordinary inequalities were and stay conflicts', () {
      expect(merged(1, '1', MergePreference.update), equals('1'));
      expect(merged('a', 'b', MergePreference.base), equals('a'));
      expect(merged(1, 2, MergePreference.update), equals(2));
      expect(merged(null, 1, MergePreference.update), equals(1));
    });

    test('a placeholder pair keeps its own equality', () {
      const left = TemplateRef('PORT', '8080');
      const right = TemplateRef('PORT', '8080');
      expect(merged(left, right, MergePreference.update), same(left),
          reason: 'equal placeholders are no conflict: the base copy survives');
      expect(
          merge(const TemplateRef('PORT', '8080'), const TemplateRef('PORT', '9090'),
              preference: MergePreference.update),
          equals(const TemplateRef('PORT', '9090')));
    });
  });

  group('nested structures follow the walk, not a new equality', () {
    test('a map reaches the scalar answer at the leaf', () {
      expect(
          merged({'a': 1}, {'a': true}, MergePreference.update),
          equals({'a': true}),
          reason: 'the object recursed and the leaf is a bool/int conflict');
      expect(merged({'a': 1}, {'a': true}, MergePreference.base),
          equals({'a': 1}));
      expect(merged({'a': 1}, {'a': 1.0}, MergePreference.update),
          equals({'a': 1}),
          reason: 'equality holds at the leaf, so no conflict and the base '
              'spelling survives inside the map too');
    });

    test('two arrays keep the whole-array rule: replace takes the preferred '
        'side verbatim', () {
      expect(merged([1], [true], MergePreference.update), equals([true]),
          reason: 'arrays were never scalars: under `replace` '
              'the whole array is the preferred side\'s, exactly as before');
      expect(merged([1], [true], MergePreference.base), equals([1]));
    });

    test('a list against a scalar is the type conflict it already was', () {
      expect(merged([1], true, MergePreference.update), equals(true));
      expect(merged(1, [true], MergePreference.base), equals(1));
    });

    test('an array of maps reaches the leaf through the recursion', () {
      // Under `both` the §49.3 identity (a separate, pinned
      // rule: `1` ≡ `true` are ONE canonical key there) decides union
      // membership; this case pins that the SCALAR conflict rule did not
      // leak into the array identity.
      expect(
          merge([
            {'a': 1}
          ], [
            {'a': true}
          ], preference: MergePreference.update, arrayMode: ArrayMergeMode.both),
          equals([
            {'a': true}
          ]),
          reason: 'identical by §49.3, so one element, and the surviving '
              'leaf is the update side');
    });
  });

  test('the merge stays pure: the new answer does not alias inputs', () {
    final base = <String, Object?>{'a': 1};
    final update = <String, Object?>{'a': true};
    final result =
        merge(base, update, preference: MergePreference.update) as Map<String, Object?>;
    expect(result['a'], isTrue);
    expect(identical(result, base), isFalse);
    expect(identical(result, update), isFalse);
    expect(base, equals({'a': 1}), reason: 'the input was not mutated');
    expect(update, equals({'a': true}));
  });
}
