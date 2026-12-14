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
/// The numeric-SPELLING half of the same decision, ratified later
/// (user option A, 2026-12-08; `TODO.md` T-114): `1` against `1.0` is a
/// conflict too, so `preference` decides it and the winner's own representation
/// survives — `merge(1, 1.0, update)` is the `double` `1.0`.
/// The retired Dart reading kept the base spelling; that carry-over of
/// the baseline's weak equality is what T-114 removes, and the reference's
/// `_merge` has no equality test in that leaf branch at all
/// (`src/aiset/merge.py:74` at `294f3db`).
///
/// What did NOT move: the shared `sameScalarValue`/`sameTreeValue` helpers
/// — which feed changed-paths, the import diff and the secret
/// pass — keep their weak numeric equality untouched (`SPEC.md` §49.3
/// pins it separately), and the §49.3 array-identity key still
/// collapses `1` ≡ `1.0` (that relaxation is confined to the conflict branch,
/// which is why `merge_array_mode_test.dart` stays green unmodified).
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
/// baseline, no `AISET_PYTHON_BASELINE`. The one exception is the
/// boundary group at the end, which asks the public
/// service surface what the UNCHANGED shared equality still decides,
/// because that is where a leak of the merge rule would show up.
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

  group('a numeric-spelling pair is a conflict and preference decides', () {
    // The ratified rule (`SPEC_.md` "adopted engine semantics", C3;
    // `TODO.md` T-114, user option A of 2026-12-08): every scalar
    // pair whose values differ is a conflict, and a pair that differs
    // only in SPELLING is such a pair. The retired reading
    // (`1` and `1.0` are one value, the base representation
    // survives even under the update preference) is what this
    // group retires.
    //
    // Every assertion here states the numeric KIND as
    // well as the value: `equals(1)` and `equals(1.0)` are
    // indistinguishable under Dart `==` (`1.0 == 1` is true), so a
    // value-only pin would pass under either reading and protect
    // nothing.
    test('int base against double update', () {
      final update = merged(1, 1.0, MergePreference.update);
      expect(update, isA<double>(),
          reason: 'the update side wins and keeps its double spelling');
      expect(update, equals(1.0));

      final base = merged(1, 1.0, MergePreference.base);
      expect(base, isA<int>(),
          reason: 'the mirror preference names the base: the int survives');
      expect(base, equals(1));
    });

    test('double base against int update', () {
      final update = merged(1.0, 1, MergePreference.update);
      expect(update, isA<int>(),
          reason: 'the mirror case of the ratified text: '
              '`merge(1.0, 1, update)` returns the int');
      expect(update, equals(1));
      expect(merged(1.0, 1, MergePreference.base), isA<double>(),
          reason: 'and the base preference keeps the base double');
    });

    test('the spelling rule does not normalize representations', () {
      // Within one kind the pair is compared by its own
      // equality, so the adopted rule removes the WEAK
      // equality without inventing a new one: different values stay
      // conflicts, equal ones stay non-conflicts, and no value is
      // rewritten into another representation.
      expect(merged(1, 2, MergePreference.update), isA<int>());
      expect(merged(1.5, 1.5, MergePreference.update), isA<double>());
      expect(merged(1.5, 1.5, MergePreference.base), isA<double>());
      // A signed zero is the one same-kind pair whose `==`
      // answer and whose SPELLING disagree: `0.0 == -0.0`
      // is true, so the retired weak equality called them one value,
      // and the reference's leaf branch prefers for any such pair. The
      // ratified text speaks of numbers whose
      // magnitude is equal and whose textual form is
      // not, which `0.0` and `-0.0` are. The pair is reachable
      // in a stored document: `Json5Document('{ a: -0.0 }')`
      // stores a `double` whose `isNegative` is true (measured,
      // and unlike the integer form `{ a: -0 }`, which
      // stores `int(0)`), so the answer is pinned
      // rather than left to the implementer.
      expect(merged(-0.0, 0.0, MergePreference.update), isA<double>());
      expect((merged(-0.0, 0.0, MergePreference.update)! as double).isNegative,
          isFalse, reason: 'the preferred side wins the spelling');
      expect((merged(-0.0, 0.0, MergePreference.base)! as double).isNegative,
          isTrue, reason: 'and so does the base side under `base`');
    });

    test('a whole double, an int and a BigInt are three spellings', () {
      // `1e22` is exactly representable as a double
      // (`5^22` fits the 53-bit mantissa), so this pair is ONE number
      // written in two kinds — a pure spelling pair, well
      // past the interoperable integer range. Reaching the `BigInt`
      // kind through the public parser is established by
      // `values_test.dart:57-65`; the merge reads the same stored trees.
      const asDouble = 1.0e22;
      final asBigInt = BigInt.parse('10000000000000000000000');
      expect(sameTreeValue(asDouble, asBigInt), isTrue,
          reason: 'the shared helper still calls them one value');
      final fromUpdate = merged(asBigInt, asDouble, MergePreference.update);
      expect(fromUpdate, isA<double>(),
          reason: 'the preferred side keeps its own kind across a '
              'same-magnitude BigInt/double spelling pair');
      expect(merged(asBigInt, asDouble, MergePreference.base), isA<BigInt>());
      expect(merged(1, BigInt.one, MergePreference.update), isA<BigInt>());
      expect(merged(1, BigInt.one, MergePreference.base), isA<int>());
    });
  });

  group('what stays equal', () {
    test('a pair spelled the same way is still one value', () {
      // Pinned AGAINST over-widening: a same-kind equal pair is NOT a
      // conflict. A value-only assertion cannot witness that, because
      // `merged(1, 1, update)` answers `1` under either reading,
      // so the observable difference is asked where it
      // lives: a no-conflict leaf returns the BASE copy, while a conflict
      // under the update preference returns the UPDATE copy. Two
      // distinct objects holding the same `BigInt` therefore
      // tell the two readings apart by identity.
      final base = BigInt.parse('10000000000000000000001');
      final update = BigInt.parse('10000000000000000000001');
      expect(identical(base, update), isFalse,
          reason: 'the witness needs two distinct equal objects');
      expect(merged(base, update, MergePreference.update), same(base),
          reason: 'one value: no conflict, so preference names no winner and '
              'the base copy survives');

      // The same answer for the ordinary kinds, and for a double
      // that is not a whole number.
      expect(merged(1, 1, MergePreference.update), isA<int>());
      expect(merged(1.0, 1.0, MergePreference.update), isA<double>());
      expect(merged(1.5, 1.5, MergePreference.update), equals(1.5));
      expect(merged(-7, -7, MergePreference.update), equals(-7));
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
      final nestedSpelling =
          merged({'a': 1}, {'a': 1.0}, MergePreference.update)!
              as Map<String, Object?>;
      expect(nestedSpelling['a'], isA<double>(),
          reason: 'the leaf is a spelling conflict, so the update double '
              'survives inside the map too (retired: the base int)');
      expect(
          merged({'a': 1}, {'a': 1.0}, MergePreference.base)!
              as Map<String, Object?>,
          equals({'a': 1}),
          reason: 'and the base preference keeps the base spelling');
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

  group('the relaxation stays LOCAL: the shared equality is untouched', () {
    // `SPEC_.md` "adopted engine semantics", C3 boundary:
    // "The relaxation is confined to the merge conflict branch: the
    // shared `sameScalarValue`/`sameTreeValue` equality used by
    // changed-paths, import diff and secret identity keeps its existing weak
    // numeric equality, which `SPEC.md` §49.3 pins separately."
    // `treeUnchanged` is the pipeline's own wrapper over the shared
    // helper, and the write gate below decides a protected
    // subtree through it, so a leak of the merge rule into
    // the shared equality is visible on the public surface.
    test('sameTreeValue still calls 1 and 1.0 one value', () {
      expect(sameTreeValue(1, 1.0), isTrue,
          reason: 'the merge now calls them two; the shared helper may not');
      expect(sameTreeValue(1.0, 1), isTrue);
      expect(sameTreeValue({'a': 1}, {'a': 1.0}), isTrue,
          reason: 'recursively, because import diff compares whole trees');
      expect(sameTreeValue(BigInt.one, 1), isTrue,
          reason: 'and the BigInt form keeps the same weak equality');
      expect(treeUnchanged({'a': 1}, {'a': 1.0}), isTrue,
          reason: 'the pipeline wrapper reports the same answer');
      // The bool half of the retired weak equality is NOT
      // part of this change either: the helper still
      // collapses it, exactly as before.
      expect(sameTreeValue(1, true), isTrue,
          reason: 'only the CONFLICT branch refuses to see through a bool');
    });

    test('a container write that changes a read_only descendant only in '
        'spelling is still not a modification of it', () async {
      // The executed consequence of the boundary:
      // `SPEC.md` amendment 8 engages a descendant's
      // protection only where the write CHANGES the protected value, and
      // "changes" is decided by the shared weak equality. So this write
      // stores. Had the spelling rule leaked into the shared
      // helper, `/box/ro` would now count as modified and
      // the write would be refused FORBIDDEN.
      const descriptor = '{ descriptor_version: "1.0", root: { type: "object", '
          'children: { box: { type: "object", children: {'
          ' ro: { type: "number", read_only: true },'
          ' edit: { type: "string" } } } } } }';
      Future<(bool stored, String? code)> setBox(String initial, String value) async {
        final service = AisetService()
          ..register(AisetDocumentRegistration(
            documentId: 'spell',
            storage: AisetMemoryStorage(initialText: initial),
            descriptorSource: descriptor,
          ));
        final pair =
            (await service.load('spell', principal: Principal.demo())).revisionPair;
        final result = await service.applyOperations(
          'spell',
          [AisetOperation(
              kind: AisetOperationKind.set, path: '/box', valueText: value)],
          expected: pair,
          principal: Principal.demo(),
        );
        return (result.stored, result.failure?.code);
      }

      final spelling = await setBox('{ box: { ro: 1, edit: "a" } }', '{ ro: 1.0, edit: "b" }');
      expect(spelling.$1, isTrue,
          reason: 'a spelling-only descendant change does not engage '
              'the read_only fence (it is not a modification)');
      expect(spelling.$2, isNull);

      // The non-vacuity half: the fence above is the WEAK EQUALITY,
      // not a general pass. A real change to the same protected
      // descendant is still refused and stores nothing.
      final changed = await setBox('{ box: { ro: 1, edit: "a" } }', '{ ro: 2, edit: "b" }');
      expect(changed.$1, isFalse, reason: 'the read_only fence is live');
      expect(changed.$2, equals('FORBIDDEN'));
    });
  });
}
