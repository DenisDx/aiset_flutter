import 'dart:collection';

import 'package:aiset_core/aiset_core.dart';
import 'package:test/test.dart';

/// The Layer-1 array-merge modes of `SPEC_.md` amendment 49 §49.2 and the
/// §49.3 identity rule, as unit tests on the merge primitive.
///
/// Pinned here:
/// * **MRG-02** — `replace` (the default) still takes the whole array from the
///   side `preference` names and never combines elements.
/// * **MRG-03** — `both` is the union by the §49.3 identity rule in the §49.3
///   **partition** result order: all scalar (non-object) elements first, then
///   all object elements, and within each group that group's base elements
///   in base order followed by each update element of the same group that is
///   identical to nothing already in it. The surviving copy of a shared
///   element is the side `preference` names.
/// * **MRG-04** — `object` takes non-object elements from the update
///   only and unions object elements exactly as `both` does.
/// * **MRG-05** — the identity relation itself: the canonical scalar key
///   (`true` ≡ `1` ≡ `1.0` ≡ `"1"`, with the accepted consequence that the
///   literal string `"1.0"` keeps its own key), arrays by membership rather
///   than position, objects structurally, `null` and a `TemplateRef` as
///   singletons outside the key space.
/// * **MRG-07** — the mode is inert everywhere but an array↔array collision, so
///   a scalar↔scalar conflict and an array↔object mismatch still go to
///   `preference` exactly as they do under `replace`, and every default
///   reproduces today's behavior.
///
/// It also pins the wire form of `arrayMode` on `mergeLabeled` (§49.5: an
/// unknown name is a `BAD_REQUEST` that names the rejected value) and the
/// amendment-38 freshness rule for both new modes.
///
/// Pure unit tests on the public merge API: hermetic, no fixture, no
/// baseline, no Python. The `merge_*/` corpus stays the `replace` regression
/// gate for the same code path.
void main() {
  /// Merges [update] onto [base] under [ArrayMergeMode.both].
  Object? bothMerge(Object? base, Object? update,
          {MergePreference preference = MergePreference.base}) =>
      merge(base, update,
          preference: preference, arrayMode: ArrayMergeMode.both);

  /// Merges [update] onto [base] under [ArrayMergeMode.object].
  Object? objectMerge(Object? base, Object? update,
          {MergePreference preference = MergePreference.base}) =>
      merge(base, update,
          preference: preference, arrayMode: ArrayMergeMode.object);

  /// The list part of a merge result; every case here merges two arrays
  /// directly or reads one array out of an object result.
  List<Object?> list(Object? result) => result! as List<Object?>;

  /// The object element at [index] of a merge result.
  Map<String, Object?> objectAt(List<Object?> result, int index) =>
      result[index]! as Map<String, Object?>;

  /// A deep read-only copy of [value]. A result node that the merge had
  /// aliased to an input would be one of these views, and writing
  /// through it would throw rather than corrupt a document.
  Object? freeze(Object? value) {
    if (value is Map) {
      return UnmodifiableMapView<String, Object?>(<String, Object?>{
        for (final entry in value.entries)
          entry.key! as String: freeze(entry.value),
      });
    }
    if (value is List) {
      return List<Object?>.unmodifiable(
          [for (final item in value) freeze(item)]);
    }
    return value;
  }

  /// Asserts that [body] is refused with the stable code [message], which is
  /// how the merge suite asserts `BAD_REQUEST`, and returns the refusal.
  MergePreferenceError expectThrows(void Function() body,
      {required String message}) {
    late MergePreferenceError error;
    try {
      body();
      fail('expected a $message refusal; the merge call returned normally');
    } on MergePreferenceError catch (e) {
      error = e;
    }
    expect(error.code, equals(message));
    return error;
  }

  group('replace keeps the whole array from one side (MRG-02)', () {
    test('elements never combine', () {
      // `replace` is the default, so naming it explicitly is the
      // same call as omitting it: that is the whole backward-compatibility
      // claim of MRG-02 and MRG-07.
      for (final mode in const <ArrayMergeMode?>[
        null,
        ArrayMergeMode.replace,
      ]) {
        final merged = list(
            mode == null ? merge([1, 2], [1, 3]) : merge([1, 2], [1, 3], arrayMode: mode));
        final chosen = list(mode == null
            ? merge([1, 2], [1, 3], preference: MergePreference.update)
            : merge([1, 2], [1, 3],
                preference: MergePreference.update, arrayMode: mode));
        expect(merged, equals([1, 2]), reason: '$mode did not keep the base array');
        expect(chosen, equals([1, 3]), reason: '$mode did not keep the update array');
        // The union that `both` produces is exactly what this
        // mode must not produce: the shared `1` is not a
        // merge point, and no element of the losing side survives.
        expect(merged, hasLength(2));
        expect(chosen, hasLength(2));
        expect(merged, isNot(equals(bothMerge([1, 2], [1, 3]))));
      }
      // A base repeat survives untouched and the update contributes nothing,
      // because the update array is not read at all under `preference: base`.
      expect(
        merge(<String, Object?>{'k': [1, 1]},
            <String, Object?>{'k': [1, 2, 1]}),
        equals({
          'k': [1, 1]
        }),
      );
    });
  });

  group('both: the §49.3 result order (MRG-03)', () {
    test('base first in base order, then each new update element', () {
      expect(bothMerge([1, 2], [1, 3]), equals([1, 2, 3]));
      // Order-independence: the same arrays written the other way
      // round in the update give the same result.
      expect(bothMerge([1, 2], [3, 1]), equals([1, 2, 3]));
      // Nothing new to add leaves the base array exactly as it was.
      expect(bothMerge([1, 2], [1, 2]), equals([1, 2]));
      // An empty update adds nothing; an empty base keeps the update.
      expect(bothMerge([1, 2], <Object?>[]), equals([1, 2]));
      expect(bothMerge(<Object?>[], [1, 2]), equals([1, 2]));
      // The mode governs an array under a shared key inside a document too.
      expect(
        merge(<String, Object?>{'k': [1, 2]}, <String, Object?>{'k': [1, 3]},
            arrayMode: ArrayMergeMode.both),
        equals({
          'k': [1, 2, 3]
        }),
      );
      expect(
        bothMerge([
          {'id': 'a'},
          {'id': 'b'}
        ], [
          {'id': 'b'},
          {'id': 'c'}
        ]),
        equals([
          {'id': 'a'},
          {'id': 'b'},
          {'id': 'c'}
        ]),
      );

      // The base is never deduplicated against itself: §49.3 partition order
      // keeps every base element, in base order.
      expect(bothMerge([1, 1], [1]), equals([1, 1]));
      expect(bothMerge([1, 2, 1], [2, 3]), equals([1, 2, 1, 3]));
      // Both update `1`s are identical to the base's `1`, which is already in
      // the result, so neither appends: the result is the single base element.
      // An update repeat against an element the update itself
      // contributed is likewise appended once.
      expect(bothMerge([1], [1, 1]), equals([1]));
      expect(bothMerge(<Object?>[], [1, 1]), equals([1]));
      // The §49.3 worked walk: base `[1, 1]`, then update `1`
      // (already there) skipped, `2` appended, `1` (already there)
      // skipped.
      expect(bothMerge([1, 1], [1, 2, 1]), equals([1, 1, 2]));
    });

    test('the surviving copy of a shared element is the preferred side', () {
      // `true` and `1` are identical but not the same value,
      // which is what makes the choice observable.
      expect(list(bothMerge([true], [1]))[0], isA<bool>());
      expect(list(bothMerge([true], [1], preference: MergePreference.update))[0],
          isA<int>());
      expect(list(bothMerge([1], [true], preference: MergePreference.update))[0],
          isA<bool>());
      expect(bothMerge(['0', false], [0]), equals(['0', false]));
      final kept = objectAt(list(bothMerge([
        {'x': 1}
      ], [
        {'x': '1'}
      ])), 0);
      expect(kept['x'], isA<int>(), reason: 'the base copy did not survive');
      final replaced = objectAt(list(bothMerge([
            {'x': 1}
          ], [
            {'x': '1'}
          ], preference: MergePreference.update)), 0);
      expect(replaced['x'], isA<String>(),
          reason: 'the update copy did not win the collision');
      // The replacement happens in place: a shared element keeps
      // its position in the base part of the result.
      expect(
        bothMerge([
          {'x': 1},
          {'y': 2}
        ], [
          {'y': '2'},
          {'z': 3}
        ], preference: MergePreference.update),
        equals([
          {'x': 1},
          {'y': '2'},
          {'z': 3}
        ]),
      );
    });
  });

  group('the §49.3 partition order on a mixed array (worked examples)', () {
    // `SPEC_.md` 49 §49.3, pinned verbatim: base `[10, a, b]`,
    // update `[20, a, c]`. The two modes agree on the object
    // group and differ on the scalar group, which is what makes the
    // pair non-vacuous: `both` keeps the base scalar `10` next to the
    // update's `20`, `object` drops `10` and has only `20`.
    test('both puts every scalar first, then every object', () {
      expect(
        bothMerge([
          10,
          {'name': 'a'},
          {'name': 'b'}
        ], [
          20,
          {'name': 'a'},
          {'name': 'c'}
        ]),
        equals([
          10,
          20,
          {'name': 'a'},
          {'name': 'b'},
          {'name': 'c'}
        ]),
      );
      // The scalar group is [base scalars in base order, then the new
      // update scalars], the object group likewise; neither group reaches
      // across the other.
      final result = list(bothMerge([
        10,
        {'name': 'a'},
        {'name': 'b'}
      ], [
        20,
        {'name': 'a'},
        {'name': 'c'}
      ]));
      expect(result[0], equals(10));
      expect(result[1], equals(20));
      expect(result.sublist(2),
          equals([
            {'name': 'a'},
            {'name': 'b'},
            {'name': 'c'}
          ]));
    });

    test('object drops the base scalar and keeps the same object group', () {
      expect(
        objectMerge([
          10,
          {'name': 'a'},
          {'name': 'b'}
        ], [
          20,
          {'name': 'a'},
          {'name': 'c'}
        ]),
        equals([
          20,
          {'name': 'a'},
          {'name': 'b'},
          {'name': 'c'}
        ]),
      );
      // The anti-vacuity pair: the two modes have identical object groups
      // and different scalar groups, so this test cannot pass by accident
      // while the `both` test above is wrong.
      final bothResult = list(bothMerge([
        10,
        {'name': 'a'},
        {'name': 'b'}
      ], [
        20,
        {'name': 'a'},
        {'name': 'c'}
      ]));
      final objectResult = list(objectMerge([
        10,
        {'name': 'a'},
        {'name': 'b'}
      ], [
        20,
        {'name': 'a'},
        {'name': 'c'}
      ]));
      expect(bothResult.whereType<Map<Object?, Object?>>(),
          equals(objectResult.whereType<Map<Object?, Object?>>()),
          reason: 'the two modes must agree on the object group');
      expect(bothResult.where((element) => element is! Map),
          equals([10, 20]),
          reason: '`both` keeps the base scalar in the scalar group');
      expect(objectResult.where((element) => element is! Map), equals([20]),
          reason: '`object` drops the base scalar');
      expect(bothResult, isNot(equals(objectResult)),
          reason: 'the mixed-array pair must differ; identical results '
              'mean the partition is not observable here');
    });

    test('the partition is invisible for a homogeneous array', () {
      // Every assertion of this shape elsewhere in the file is unchanged
      // by the partition, because all of its elements share one category.
      expect(bothMerge([1, 2], [1, 3]), equals([1, 2, 3]));
      expect(bothMerge([1, 2], [3, 1]), equals([1, 2, 3]));
      expect(
        bothMerge([
          {'a': 1},
          {'b': 2}
        ], [
          {'b': 2},
          {'c': 3}
        ]),
        equals([
          {'a': 1},
          {'b': 2},
          {'c': 3}
        ]),
      );
    });
  });

  group('the §49.3 canonical key (MRG-05)', () {
    test('one key class is one element; a String keeps its own key', () {
      for (final pair in const <(Object, Object)>[
        (1, 1.0),
        (1, '1'),
        (1.0, '1'),
        (true, 1),
        (true, 1.0),
        (true, '1'),
        (false, 0),
        (false, '0'),
        (0, '0'),
        (0.0, '0'),
        (2.5, '2.5'),
        (-3.0, '-3'),
      ]) {
        final result = list(bothMerge([pair.$1], [pair.$2]));
        expect(result, hasLength(1),
            reason: '${pair.$1} and ${pair.$2} must share one key');
      }
      // The surviving copy is the base's own value, with its own type.
      expect(list(bothMerge([2.5], ['2.5']))[0], isA<double>());
      expect(list(bothMerge([0.0], ['0']))[0], isA<double>());
      expect(list(bothMerge([true], ['1']))[0], isA<bool>());
      expect(list(bothMerge(['0'], [false]))[0], isA<String>());
      // ...and under the other preference, the update's.
      expect(list(bothMerge([2.5], ['2.5'], preference: MergePreference.update))[0],
          isA<String>());

      // The other half of the key rule: a `String` is its own key, so the
      // number `1.0` has the key `1` and the literal string `"1.0"` is a
      // different element; `both` keeps both.
      final result = list(bothMerge([1.0], ['1.0']));
      expect(result, hasLength(2));
      expect(result[0], isA<double>(), reason: 'the base kept its double');
      expect(result[1], isA<String>(), reason: 'the update appended its string');
      expect(bothMerge(['1'], ['1.0']), equals(['1', '1.0']));
      expect(bothMerge([1.5], ['1.50']), equals([1.5, '1.50']));
      expect(bothMerge(['1.50'], [1.5]), equals(['1.50', 1.5]));
      // Two whole key classes in the base stay as they stand, and an
      // update element matching either one adds nothing.
      expect(bothMerge([1.0, '1'], [1]), equals([1.0, '1']));
      expect(bothMerge([1.0, '1'], ['1', 1.0]), equals([1.0, '1']));
      // A string that is not a decimal form is ordinary data.
      expect(bothMerge(['a'], ['a']), equals(['a']));
      expect(bothMerge(['a'], ['b']), equals(['a', 'b']));
    });

    test('objects are structural, arrays are by membership', () {
      // Objects: same key set, every value identical, recursively.
      expect(
        bothMerge([
          {'a': 1},
          {'b': 2}
        ], [
          {'b': 2},
          {'c': 3}
        ]),
        equals([
          {'a': 1},
          {'b': 2},
          {'c': 3}
        ]),
      );
      expect(
        bothMerge([
          {'a': 1},
          {'b': 2}
        ], [
          {'b': 2},
          {'c': 3}
        ], preference: MergePreference.update),
        equals([
          {'a': 1},
          {'b': 2},
          {'c': 3}
        ]),
      );
      // Key order in the source does not break identity.
      expect(
        bothMerge([
          {'a': 1, 'b': 2}
        ], [
          {'b': 2, 'a': 1}
        ]),
        equals([
          {'a': 1, 'b': 2}
        ]),
      );
      // A different key set is a different element.
      expect(
        bothMerge([
          {'a': 1}
        ], [
          {'a': 1, 'b': 2}
        ]),
        hasLength(2),
      );
      // Identity is recursive, so the nested `1.0` matches the nested `1`
      // and the preferred copy is the whole nested object.
      final keptNested = objectAt(
          list(bothMerge([
            {
              'a': {'b': 1}
            }
          ], [
            {
              'a': {'b': 1.0}
            }
          ])), 0);
      expect(keptNested, equals({
        'a': {'b': 1}
      }));
      // Under the other preference the whole nested object the
      // update carried is the survivor, so the nested value is the
      // update's double and not the base's int.
      final wonNested = objectAt(
          list(bothMerge([
                {
                  'a': {'b': 1}
                }
              ], [
                {
                  'a': {'b': 1.0}
                }
              ], preference: MergePreference.update)), 0);
      expect(wonNested['a'], isA<Map<String, Object?>>(),
          reason: 'the nested object was not normalized to plain data');
      expect((wonNested['a']! as Map<String, Object?>)['b'], isA<double>(),
          reason: 'the recursive identity did not take the preferred copy');
      // Arrays as elements: identity is by membership, so
      // order never breaks it and counts are not compared.
      expect(
        bothMerge([
          [1, 2]
        ], [
          [2, 1]
        ]),
        equals([
          [1, 2]
        ]),
      );
      expect(
        bothMerge([
          [1, 1]
        ], [
          [1]
        ]),
        hasLength(1),
      );
      expect(
        bothMerge([
          [1]
        ], [
          [1, 1]
        ]),
        hasLength(1),
      );
      // An array missing a member of the other is a different element.
      expect(
        bothMerge([
          [1, 2]
        ], [
          [1, 2, 3]
        ]),
        hasLength(2),
      );
      expect(
        bothMerge([
          [1, 1]
        ], [
          <Object?>[]
        ]),
        hasLength(2),
      );
      // Membership applies inside an object element too.
      expect(
        bothMerge([
          {
            'k': [1, 2]
          }
        ], [
          {
            'k': [2, 1]
          }
        ]),
        hasLength(1),
      );
    });

    test('null and a TemplateRef are outside the key space', () {
      // `null` is identical only to `null`, never to the falsy key `0`.
      expect(bothMerge([null], [null]), equals([null]));
      expect(bothMerge([null], [0]), equals([null, 0]));
      expect(bothMerge([null], ['0']), hasLength(2));
      // A placeholder is one opaque value, identical only to itself;
      // it is never resolved or compared field by field.
      expect(
        bothMerge([
          const TemplateRef('PORT', '8080')
        ], [
          const TemplateRef('PORT', '8080')
        ]),
        equals([
          const TemplateRef('PORT', '8080')
        ]),
      );
      expect(
        bothMerge([
          const TemplateRef('A')
        ], [
          const TemplateRef('B')
        ]),
        hasLength(2),
      );
      expect(
        bothMerge([
          const TemplateRef('A'),
          1
        ], [
          const TemplateRef('A'),
          2
        ]),
        equals([
          const TemplateRef('A'),
          1,
          2
        ]),
      );
      // A placeholder is not a string, and a string is not a key.
      expect(bothMerge(['A'], [const TemplateRef('A')]), hasLength(2));
    });
  });

  group('object mode (MRG-04)', () {
    test('non-object elements come from the update only', () {
      // §49.2 with the §49.3 **partition** order: the update's scalar group
      // stands first (the base's non-objects are dropped, so the base
      // scalar `10` is gone and `20` is the update's own scalar) and the
      // object group follows it, unioned base-first exactly as in `both`.
      expect(
        objectMerge([10, {'name': 'a'}, {'name': 'b'}],
            [20, {'name': 'a'}, {'name': 'c'}]),
        equals([
          20,
          {'name': 'a'},
          {'name': 'b'},
          {'name': 'c'}
        ]),
      );
      // The dropped base scalar is gone regardless of `preference`, the
      // shared object is not duplicated, and the partition order does not
      // depend on `preference` either.
      expect(
        objectMerge([10, {'name': 'a'}, {'name': 'b'}],
            [20, {'name': 'a'}, {'name': 'c'}],
            preference: MergePreference.update),
        equals([
          20,
          {'name': 'a'},
          {'name': 'b'},
          {'name': 'c'}
        ]),
      );
      expect(list(objectMerge([10, {'name': 'a'}], [20, {'name': 'a'}]))
          .where((element) => element == 10), isEmpty);
      // A homogeneous scalar list is replaced wholesale, repeats and order
      // included: the update's own list is the answer for that part.
      expect(objectMerge([1, 2], [3]), equals([3]));
      expect(objectMerge([1, 2], [3, 4]), equals([3, 4]));
      expect(objectMerge([1, 2], [2, 1]), equals([2, 1]));
      expect(objectMerge([1, 2], [1, 1]), equals([1, 1]));
      // An empty update drops every base non-object.
      expect(objectMerge([1, 2], <Object?>[]), isEmpty);
      // `null`, a placeholder and a nested array are non-objects too.
      expect(
        objectMerge([1, 2], [
          null,
          const TemplateRef('A'),
          [7]
        ]),
        equals([
          null,
          const TemplateRef('A'),
          [7]
        ]),
      );
      // A base placeholder is dropped with the rest of
      // them, so the update's own placeholder is the survivor.
      expect(
        objectMerge([
          const TemplateRef('A'),
          1
        ], [
          const TemplateRef('A'),
          2
        ]),
        equals([
          const TemplateRef('A'),
          2
        ]),
      );
    });

    test('object elements union by the §49.3 rule, exactly as in both', () {
      final base = [
        {'a': 1},
        {'b': 2}
      ];
      final update = [
        {'b': 2},
        {'c': 3}
      ];
      expect(
        objectMerge(base, update),
        equals([
          {'a': 1},
          {'b': 2},
          {'c': 3}
        ]),
      );
      // The invariant of §49.2: on an all-object array the two
      // modes agree, for both preferences.
      for (final preference in MergePreference.values) {
        expect(
          sameTreeValue(
            objectMerge(base, update, preference: preference),
            bothMerge(base, update, preference: preference),
          ),
          isTrue,
          reason: 'object mode must behave as `both` for an all-object array',
        );
      }
      // A homogeneous list of objects is combined, not replaced: this is the
      // mode the amendment recommends for a real configuration.
      expect(
        objectMerge([
          {'id': 'a'}
        ], [
          {'id': 'a'},
          {'id': 'b'}
        ]),
        equals([
          {'id': 'a'},
          {'id': 'b'}
        ]),
      );
      // A repeat inside the base is base data and survives, as in `both`.
      expect(
        objectMerge([
          {'a': 1},
          {'a': 1}
        ], [
          {'a': 1},
          {'b': 2}
        ]),
        equals([
          {'a': 1},
          {'a': 1},
          {'b': 2}
        ]),
      );
      // An update object that collides with a base object is not appended,
      // and the surviving copy follows `preference`.
      expect(
        objectMerge([
          {'x': 1}
        ], [
          {'x': '1'}
        ]),
        equals([
          {'x': 1}
        ]),
      );
      expect(
        objectMerge([
          {'x': 1}
        ], [
          {'x': '1'}
        ], preference: MergePreference.update),
        equals([
          {'x': '1'}
        ]),
      );
      // Base objects keep the front even when the update has none.
      expect(
        objectMerge([
          {'a': 1}
        ], <Object?>[]),
        equals([
          {'a': 1}
        ]),
      );
    });
  });

  group('the mode is inert outside an array↔array collision (MRG-07)', () {
    test('a scalar↔scalar conflict still goes to preference', () {
      for (final mode in ArrayMergeMode.values) {
        for (final preference in MergePreference.values) {
          final reference = merge('a', 'b', preference: preference);
          final result =
              merge('a', 'b', preference: preference, arrayMode: mode);
          expect(result, equals(reference),
              reason: '$mode must not change a scalar conflict');
          expect(result, isNot(isA<List<Object?>>()),
              reason: '$mode combined two scalars into a list');
        }
      }
      // And the array-merge key class must not leak into that branch: §49.3
      // forbids reusing the canonical key there. The
      // `1`-with-`true` "equality" that used to be asserted here was the
      // retired weak scalar equality (the baseline's `True == 1`),
      // which the ratified adoption removes: a type-distinct
      // pair is a conflict and `preference` decides (`SPEC.md` §7,
      // `SPEC_.md` "adopted engine semantics" — the C3/D-6
      // merge-equality adoption). The numeric-SPELLING half of
      // the same decision (`SPEC_.md` C3, `TODO.md` T-114) landed later:
      // `1` against `1.0` is a conflict too, so the preferred side's
      // own representation survives. This branch is where that
      // rule is tested against the array-merge key: §49.3
      // calls `1` and `1.0` ONE canonical key, so a
      // conflict branch that consulted the key would see no conflict
      // and drop the preferred double. §49.3 forbids that reuse,
      // and the assertion below is the guard.
      for (final mode in [ArrayMergeMode.both, ArrayMergeMode.object]) {
        expect(merge(1, true, arrayMode: mode), equals(1),
            reason: '$mode applied the array-merge key to a conflict');
        expect(merge(1, true, preference: MergePreference.update, arrayMode: mode),
            equals(true),
            reason: 'a bool/int conflict goes to preference, '
                'not to the retired weak equality');
        expect(merge(1, '1', arrayMode: mode), equals(1));
        expect(
          merge(1, '1', preference: MergePreference.update, arrayMode: mode),
          equals('1'),
        );
        expect(
            merge(1, 1.0,
                preference: MergePreference.update, arrayMode: mode),
            isA<double>(),
            reason: '$mode read the §49.3 canonical key inside a scalar '
                'conflict: `1` and `1.0` are one key there, but a '
                'spelling pair is a CONFLICT here (`SPEC_.md`, C3)');
        expect(merge(1, 1.0, arrayMode: mode), isA<int>(),
            reason: 'and the base preference keeps the base int under '
                'every mode');
      }
    });

    test('an array↔non-array mismatch still goes to preference', () {
      const cases = <(Object?, Object?)>[
        ([1, 2], 'x'),
        ([1, 2], null),
        ([1, 2], <String, Object?>{'a': 1}),
        (<String, Object?>{'a': 1}, [1, 2]),
      ];
      for (final mode in [ArrayMergeMode.both, ArrayMergeMode.object]) {
        for (final (base, update) in cases) {
          for (final preference in MergePreference.values) {
            final reference = merge(base, update, preference: preference);
            final result =
                merge(base, update, preference: preference, arrayMode: mode);
            expect(result, equals(reference),
                reason: '$mode changed an array↔non-array mismatch');
          }
        }
      }
      expect(bothMerge([1, 2], 'x'), equals([1, 2]));
      expect(bothMerge([1, 2], 'x', preference: MergePreference.update),
          equals('x'));
      expect(
        objectMerge([1, 2], 'x'), equals([1, 2]),
        reason: 'object mode must not splice scalars into a mismatched array',
      );
      expect(
        objectMerge([1, 2], <String, Object?>{'a': 1},
            preference: MergePreference.update),
        equals({
          'a': 1
        }),
      );
    });
  });

  group('the wire form of arrayMode (§49.5, MRG-07)', () {
    test('the three names behave as the enum, and replace is the default', () {
      expect(mergeLabeled([1, 2], [1, 3], arrayMode: 'both'), equals([1, 2, 3]));
      // The wire default IS `replace`: an omitted `arrayMode` keeps
      // the whole base array, and naming the value gives the same thing.
      expect(mergeLabeled([1, 2], [1, 3]), equals([1, 2]),
          reason: 'an omitted arrayMode must be `replace`');
      expect(mergeLabeled([1, 2], [1, 3], preference: 'update'), equals([1, 3]));
      expect(mergeLabeled([1, 2], [3, 4], arrayMode: 'object'), equals([3, 4]));
      // Each wire name maps to its enum value on the same inputs.
      for (final (label, mode) in const [
        ('replace', ArrayMergeMode.replace),
        ('both', ArrayMergeMode.both),
        ('object', ArrayMergeMode.object),
      ]) {
        final base = [10, {'name': 'a'}, {'name': 'b'}];
        final update = [20, {'name': 'a'}, {'name': 'c'}];
        expect(
          mergeLabeled(base, update, arrayMode: label),
          equals(merge(base, update, arrayMode: mode)),
          reason: 'the wire name $label is not the enum value',
        );
      }
      // The labeled form selects the surviving copy of a collision too.
      expect(
        mergeLabeled([true], [1], preference: 'update', arrayMode: 'both'),
        equals([1]),
      );
      expect(
          list(mergeLabeled([true], [1],
                  preference: 'update', arrayMode: 'both'))[0],
          isA<int>());
      // The view-returning entry takes the mode and keeps the result read-only.
      final views = mergeAsViews([1, 2], [1, 3], arrayMode: ArrayMergeMode.both);
      expect(views, equals([1, 2, 3]));
      expect(() => list(views).add(4), throwsUnsupportedError);
      expect(
        mergeAsViews([10, {'name': 'a'}], [20, {'name': 'a'}, {'name': 'c'}],
            arrayMode: ArrayMergeMode.object),
        equals([
          20,
          {'name': 'a'},
          {'name': 'c'}
        ]),
      );
    });

    test('an unknown arrayMode is a BAD_REQUEST naming the bad value', () {
      final error = expectThrows(
        () => mergeLabeled(<String, Object?>{}, <String, Object?>{},
            arrayMode: 'sideways'),
        message: 'BAD_REQUEST',
      );
      expect(error.arrayMode, equals('sideways'));
      expect(error.message, contains('arrayMode'));
      expect(error.message, contains("'sideways'"));
      expect(error.message, contains('replace'));
      expect(error.message, contains('both'));
      expect(error.message, contains('object'));
      // Only the three exact names are accepted, and the refusal comes before
      // any merge work.
      for (final rejected in const [
        'Both',
        'BOTH',
        'union',
        'REPLACE',
        'Object',
        '',
        'replace ',
        'both,',
      ]) {
        final refusal = expectThrows(
          () => mergeLabeled([1, 2], [1, 3], arrayMode: rejected),
          message: 'BAD_REQUEST',
        );
        expect(refusal.arrayMode, equals(rejected));
      }
      // The preference argument keeps its own existing refusal, and the two
      // rejections are reported separately.
      final preferenceError = expectThrows(
        () => mergeLabeled(<String, Object?>{}, <String, Object?>{},
            preference: 'sideways'),
        message: 'BAD_REQUEST',
      );
      expect(preferenceError.arrayMode, isNull);
      expect(preferenceError.message, contains('prefer'));
      expect(preferenceError.message, contains("'sideways'"));
    });
  });

  group('the merged array is fresh (§49.2, amendment 38)', () {
    test('writing through the result cannot reach either input', () {
      for (final mode in [ArrayMergeMode.both, ArrayMergeMode.object]) {
        final baseBacking = <Object?>[
          {
            'name': 'shared',
            'deep': [
              {'leaf': 'base'}
            ]
          },
          {
            'name': 'baseOnly',
            'deep': [
              {'leaf': 'base'}
            ]
          },
        ];
        final updateBacking = <Object?>[
          {
            'name': 'shared',
            'deep': [
              {'leaf': 'base'}
            ]
          },
          {
            'name': 'updateOnly',
            'deep': [
              {'leaf': 'update'}
            ]
          },
        ];
        final baseSnapshot = mutableCopy(baseBacking);
        final updateSnapshot = mutableCopy(updateBacking);
        // The inputs are frozen, so a result element that the
        // merge aliased straight out of an input would throw here rather than
        // silently write into a document.
        final result = list(
            merge(freeze(baseBacking), freeze(updateBacking), arrayMode: mode));
        expect(result, hasLength(3), reason: '$mode lost an element');

        for (final element in result) {
          final node = element! as Map<String, Object?>;
          node['written'] = mode.label;
          list(node['deep']).add('appended');
          node['deep'] = 'replaced';
        }
        result.add(<String, Object?>{'extra': true});

        expect(sameTreeValue(baseBacking, baseSnapshot), isTrue,
            reason: '$mode merged into its base input');
        expect(sameTreeValue(updateBacking, updateSnapshot), isTrue,
            reason: '$mode merged into its update input');
        // The writes really landed on the result, so the two
        // checks above are not passing because nothing was written at all.
        expect(objectAt(result, 0)['written'], equals(mode.label));
        expect(objectAt(result, 0)['deep'], equals('replaced'));
        expect(objectAt(result, 2)['name'], equals('updateOnly'));
      }
    });

    test('the winning copy of a collision is a copy, not the update node',
        () {
      // `1` and `"1"` are identical, so these two elements collide and the
      // result holds one of them.
      final baseBacking = <Object?>[
        {'v': 1}
      ];
      final updateBacking = <Object?>[
        {'v': '1'}
      ];
      final result = list(merge(freeze(baseBacking), freeze(updateBacking),
          preference: MergePreference.update, arrayMode: ArrayMergeMode.both));
      expect(result, hasLength(1));
      // The element the update won is the update's value, and it is a copy
      // of its own: writing through it must not reach either input.
      expect(objectAt(result, 0)['v'], isA<String>());
      expect(identical(result[0], updateBacking[0]), isFalse);
      expect(identical(result[0], baseBacking[0]), isFalse);
      objectAt(result, 0)['v'] = 'written';
      expect(baseBacking, equals([
        {'v': 1}
      ]), reason: 'the merge wrote through the result into the base');
      expect(updateBacking, equals([
        {'v': '1'}
      ]), reason: 'the merge wrote through the result into the update');
      expect(objectAt(result, 0)['v'], equals('written'),
          reason: 'nothing was written, so this case proves nothing');
    });
  });
}
