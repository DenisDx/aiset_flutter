/// The engine semantics the user ratified for the aiset 0.1.1
/// compatibility sync (`SPEC_.md` "Compatibility sync
/// with aiset 0.1.1: adopted engine semantics", decisions D-1, D-2, D-3,
/// D-5, C7d and C7h; `SPEC.md` §5, §7 and §12), plus the one
/// DELIBERATE divergence registered beside them (D-4,
/// `SPEC_.md` "deliberate divergence on union drift-drop").
///
/// Each decision is pinned at the level the requirement speaks at —
/// the observable answer of the public surface — and pinned for EVERY
/// site that asks the same question, because the whole point of D-1 is
/// that the product has one governed-key predicate:
///
/// * **D-1 `key_pattern` is a full match, uniformly.** The descriptor node
///   lookup, the validator, the resolver and the write gate agree on which
///   keys an object governs, so a leading-anchored pattern that does not
///   exhaust the key governs nothing at any of the four sites. The
///   remaining dialect dimension of the retired A25
///   split is closed by the one `governsKey` entry point (P02A-01).
/// * **D-2 the exact-representability range covers integer-valued
///   `number` nodes.** A whole number outside the interoperable range is
///   refused under `number` exactly as it is under `int`, and a fractional
///   value is still not this rule's subject.
/// * **D-3 depth overflow is a pre-write `operation` veto.**
/// * **D-5 an absent `read_only` child reports `edit: true`** and
///   agrees with the write gate that creates it.
/// * **D-4 the union drift-drop stays refused** — the registered
///   divergence, pinned so its corpus anchor is not the only proof.
/// * **C7d a union that admits no null reports the rule NAME `union`.** The
///   accept/reject answer for a null is unchanged from the corrected behavior
///   the validator already had; only the stable rule name moved.
/// * **UNION-NULL a union that declares `nullable: true` admits null itself.**
///   The ratified companion of C7d (`SPEC_.md` "Union null governance: the
///   union's own `nullable` flag is honored"): the union's own flag is checked
///   BEFORE the alternatives, so it admits a null no alternative admits.
/// * **C7h provenance records every contributing reference.**
///
/// Hermetic: no fixture file, no Python clone, no `AISET_PYTHON_BASELINE`.
library;

import 'package:aiset_core/aiset_core.dart';
import 'package:test/test.dart';

/// An object whose dynamic keys are governed by [pattern].
///
/// `^w` is the retired prefix idiom: under a full match it governs `w`
/// alone. `^w.*` is the anchored spelling that keeps the old
/// coverage.
String governedObject(String pattern) =>
    '{ descriptor_version: "1.0", root: { type: "object", children: {'
        ' s: { type: "object", key_pattern: "$pattern", '
        ' additional_children: { type: "int" } } } } }';

/// An object node with one [type] child, for the numeric and
/// union groups.
String oneChild(String name, String body) =>
    '{ descriptor_version: "1.0", root: { type: "object", children: {'
        ' $name: { $body } } } }';

/// Recursive row lookup on a tree fragment: the capability rows travel
/// as a nesting (`/box` is a child of the root row, `/box/ro` a
/// child of `/box`).
AisetTreeNode? rowAt(AisetTreeNode node, String path) {
  if (node.path == path) return node;
  for (final child in [...?node.children, ...?node.items]) {
    final found = rowAt(child, path);
    if (found != null) return found;
  }
  return null;
}

void main() {
  group('D-1: key_pattern governs by full match', () {
    test('the node lookup refuses a key the pattern only prefixes', () {
      final compiled = compileDescriptor(governedObject('^w'));
      expect(compiled.nodeAt('/s/w')!.type, equals('int'),
          reason: 'a pattern that exhausts the key still governs it');
      expect(compiled.nodeAt('/s/worker'), isNull,
          reason: 'the retired behavior governed `worker` from `^w`');
      expect(compiled.nodeAt('/s/xworker'), isNull);
    });

    test('an anchored pattern keeps the coverage the prefix gave', () {
      final compiled = compileDescriptor(governedObject(r'^w.*'));
      expect(compiled.nodeAt('/s/worker')!.type, equals('int'));
      expect(compiled.nodeAt('/s/xworker'), isNull);
    });

    test('the full match is the engine\'s own, not one prefix attempt', () {
      // `w|wor` against `wor`: an implementation that anchored both ends but
      // refused to backtrack picks `w` and fails; the engine
      // tries the longer alternative and the full match succeeds.
      final compiled = compileDescriptor(governedObject('w|wor'));
      expect(compiled.nodeAt('/s/wor')!.type, equals('int'),
          reason: 'an alternative that exhausts the key governs it');
      expect(compiled.nodeAt('/s/worker'), isNull,
          reason: 'and no alternative covers the longer key');
    });

    test('the validator agrees with the node lookup', () {
      final compiled = compileDescriptor(governedObject('^w'));
      final issues =
          validateDocument({'s': {'worker': 1}}, compiled.root).issues;
      expect(issues.map((i) => '${i.rule}@${i.path}'),
          equals(['key_pattern@/s/worker']),
          reason: 'a key no site governs is reported by every site');
      expect(validateDocument({'s': {'w': 1}}, compiled.root).valid, isTrue);
    });

    test('the resolver refuses to substitute under a key it does not govern',
        () {
      final compiled = compileDescriptor(
          '{ descriptor_version: "1.0", root: { type: "object", children: {'
              ' s: { type: "object", key_pattern: "^ok",'
              ' additional_children: { type: "string", env: { allowed: true } }'
              ' } } } }');
      // The same shape the corpus case uses: a quoted
      // placeholder string under a governed key.
      final stored = {
        's': {'okA': r'${V}'}
      };
      final result = buildEffective(
          stored, compiled.root, const Resolver(environment: {'V': 'x'}));
      expect(result.value, equals({
        's': {'okA': r'${V}'}
      }),
          reason: 'the retired prefix behavior resolved `okA` from `^ok` to "x"; '
              'a full match does not govern the key, so the placeholder stays '
              'literal (the corpus case governed_key_pattern_match_resolved)');
      expect(result.provenance['/s/okA']!.kind, ProvenanceKind.file,
          reason: 'and the unresolved value keeps its own provenance');
      // The governed key itself still resolves: the
      // predicate narrowed which keys govern, not how a governed
      // key behaves.
      final governed = buildEffective(
        {
          's': {'ok': r'${V}'}
        },
        compiled.root,
        const Resolver(environment: {'V': 'x'}),
      );
      expect(governed.value, equals({
        's': {'ok': 'x'}
      }));
      expect(governed.provenance['/s/ok']!.kind, ProvenanceKind.environment);
    });

    test('the write gate shares the one predicate', () {
      final compiled = compileDescriptor(governedObject('^w'));
      final governed = compiled.nodeAt('/s')!;
      expect(keyMatchesPattern(governed.keyPattern!, 'worker'), isFalse,
          reason: 'the gate and the node lookup agree on the prefix case');
      expect(keyMatchesPattern(governed.keyPattern!, 'w'), isTrue);
      expect(keyMatchesPattern(r'^w.*', 'worker'), isTrue,
          reason: 'the anchored spelling keeps the retired coverage');
    });

    test('every governance site answers one question identically', () {
      // The invariant D-1 exists to protect: no key is admitted by
      // one governance site and refused by another. The validator
      // column counts BOTH of its governance answers as
      // non-governance: the `key_pattern` refusal, and the
      // `pattern`/`pattern_length` dialect refusal that
      // `governsKey` — the one entry point — also refuses
      // everywhere else.
      const keys = ['w', 'wo', 'worker', 'xworker', 'W', ''];
      for (final pattern in ['^w', r'^w.*', 'worker', r'^[a-z]+$', 'w|wor']) {
        final compiled = compileDescriptor(governedObject(pattern));
        for (final key in keys) {
          final governedByLookup = compiled.nodeAt('/s/$key') != null;
          final governedByValidator = validateDocument({
            's': {key: 1}
          }, compiled.root)
              .issues
              .every((i) =>
                  i.rule != 'key_pattern' &&
                  i.rule != 'pattern' &&
                  i.rule != 'pattern_length');
          expect(governedByValidator, equals(governedByLookup),
              reason: 'pattern "$pattern", key "$key": the validator and the '
                  'node lookup disagree');
          expect(keyMatchesPattern(pattern, key), equals(governedByLookup),
              reason: 'pattern "$pattern", key "$key": the write gate and the '
                  'node lookup disagree');
        }
      }
    });

    test('an outside-dialect but compilable pattern governs nothing at ANY '
        'site (P02A-01)', () {
      // The A25-class split on its remaining, DIALECT dimension:
      // `(?=a)a` compiles here and the bare full-match
      // predicate would govern `a`, while the validator's
      // dialect check and the write gate refused it. One
      // entry point (`governsKey`: dialect check, then match)
      // means all four sites answer the same question
      // (`SPEC_.md` "adopted engine semantics", D-1 as ratified;
      // finding P02A-01).
      const pattern = r'(?=a)a';
      expect(checkPatternDialect(pattern).ok, isFalse,
          reason: 'a lookaround is outside the accepted dialect (§1.2), '
              'yet the engine compiles it — the shape this item pins');
      expect(RegExp('^(?:$pattern)\$').hasMatch('a'), isTrue,
          reason: 'the raw full match ALONE would govern `a`: this is '
              'exactly why no site may ask it without the dialect gate');

      // Site 1: the single entry point itself.
      expect(governsKey(pattern, 'a'), isFalse);
      // Site 2: the write gate (its exported name for the question).
      expect(keyMatchesPattern(pattern, 'a'), isFalse);
      // Site 3: the descriptor node lookup.
      final compiled = compileDescriptor(governedObject(pattern));
      expect(compiled.nodeAt('/s/a'), isNull,
          reason: 'the lookup must not govern what the gate refuses');
      // Site 4: the validator reports the dialect problem, and
      // governance follows the same answer.
      final issues = validateDocument({
        's': {'a': 1}
      }, compiled.root)
          .issues;
      expect(issues.map((i) => i.rule), contains('pattern'),
          reason: 'the pattern itself is the reported problem');
      expect(issues.any((i) => i.rule == 'key_pattern'), isFalse,
          reason: 'and no key is governed, so no key_pattern refusal '
              'can be issued against it');

      // The resolver column: an env placeholder under a key only an
      // outside-dialect pattern would govern stays literal, exactly as
      // under a non-matching pattern (D-1's `okA` case above).
      final resolverCompiled = compileDescriptor(
          '{ descriptor_version: "1.0", root: { type: "object", children: {'
              ' s: { type: "object", key_pattern: "(?=a)a", '
              ' additional_children: { type: "string", env: { allowed: true } }'
              ' } } } }');
      final result = buildEffective(
        {
          's': {'a': r'${V}'}
        },
        resolverCompiled.root,
        const Resolver(environment: {'V': 'x'}),
      );
      expect(result.value, equals({
        's': {'a': r'${V}'}
      }), reason: 'ungoverned: the placeholder is not substituted');
    });
  });

  group('D-2: the exact range covers integer-valued number nodes', () {
    test('a whole number outside the range is refused under number', () {
      final compiled = compileDescriptor(oneChild('a', 'type: "number"'));
      final issues = validateDocument(
              {'a': BigInt.parse('1${'0' * 40}')}, compiled.root)
          .issues;
      expect(issues.map((i) => '${i.rule}@${i.path}'),
          equals(['exact_range@/a']),
          reason: 'the retired behavior checked the range for int only');
    });

    test('an integer-valued double beyond the bound is refused too', () {
      final compiled = compileDescriptor(oneChild('a', 'type: "number"'));
      final issues = validateDocument(
              {'a': double.parse('9007199254740992.0')}, compiled.root)
          .issues;
      expect(issues.map((i) => i.rule), equals(['exact_range']));
    });

    test('the range issue joins the bound issue, as the baseline does', () {
      final compiled = compileDescriptor(
          oneChild('a', 'type: "number", maximum: 9007199254740993'));
      final issues =
          validateDocument({'a': 9007199254740994}, compiled.root).issues;
      expect(issues.map((i) => i.rule), containsAll(['exact_range', 'maximum']),
          reason: 'both violations are reported for one value');
    });

    test('the int rule is unchanged', () {
      final compiled = compileDescriptor(oneChild('a', 'type: "int"'));
      expect(
          validateDocument({'a': 9007199254740992}, compiled.root)
              .issues
              .map((i) => i.rule),
          equals(['exact_range']));
      expect(validateDocument({'a': 9007199254740991}, compiled.root).valid,
          isTrue);
    });

    test('a fractional number is not this rule\'s subject', () {
      // The check runs on an integral value only: a fraction
      // is exactly what a `number` node exists to hold.
      final compiled = compileDescriptor(oneChild('a', 'type: "number"'));
      expect(validateDocument({'a': 1.5}, compiled.root).valid, isTrue);
      expect(validateDocument({'a': 9.5}, compiled.root).valid, isTrue);
    });

    test('a string node beyond the range stays a type issue', () {
      // The gate is scoped to int/number: an unrelated type is
      // never reported under exact_range.
      final compiled = compileDescriptor(oneChild('a', 'type: "string"'));
      expect(validateDocument({'a': 9007199254740992}, compiled.root)
              .issues
              .map((i) => i.rule),
          equals(['type']));
    });
  });

  group('D-2: the doctor offers no repair the validator would refuse', () {
    // The doctor's `coerce` and `clamp` plans write a
    // value, so each plan has to satisfy the same range rule the
    // constraint walk enforces. D-2 widened that rule to an
    // integer-valued `number`, and these two pins are the boundary the
    // widening moves: a whole number the widened rule now
    // refuses gets NO repair, while an ordinary fraction keeps its
    // own.
    const numberDoc = 'number_range';

    Future<AisetDoctorReport> diagnose({
      required String descriptor,
      required String source,
    }) async {
      final storage = AisetMemoryStorage(initialText: source);
      final service = AisetService()
        ..register(AisetDocumentRegistration(
          documentId: numberDoc,
          storage: storage,
          descriptorSource: descriptor,
        ));
      return service.doctor(numberDoc, principal: Principal.demo());
    }

    test('a whole-number literal beyond the range is not coerced '
        'into a `number` node', () async {
      final report = await diagnose(
        descriptor: '{ descriptor_version: "1.0", root: { type: "object", '
            'children: { a: { type: "number", apply: "live" } } } }',
        source: '{ a: "1e20" }',
      );
      final issue = [
        for (final i in report.issues)
          if (i.path == '/a') i
      ].single;
      expect(issue.rule, equals('type'));
      expect(issue.fix, isNull,
          reason: '1e20 is a whole number outside the interoperable exact '
              'range, so D-2 makes the validator refuse the coerced value; '
              'the doctor must not offer a repair it would then '
              'have to reject');
      expect(report.applied, isFalse);
    });

    test('a fractional literal is still coerced: the range rule does not '
        'speak about a value with a fraction', () async {
      final report = await diagnose(
        descriptor: '{ descriptor_version: "1.0", root: { type: "object", '
            'children: { a: { type: "number", apply: "live" } } } }',
        source: '{ a: "2.5" }',
      );
      final issue = [
        for (final i in report.issues)
          if (i.path == '/a') i
      ].single;
      expect(issue.fix, equals(AisetDoctorFixClass.coerce),
          reason: 'the widened range rule must not silently disable the '
              'ordinary number coercion');
      expect(issue.toMap()['after'], equals(2.5));
    });

    test('a clamp to an out-of-range bound is still refused', () async {
      // The pre-existing `int`-side guard, unchanged by
      // D-2, and the `number` twin of the same reasoning.
      for (final type in ['int', 'number']) {
        final report = await diagnose(
          descriptor: '{ descriptor_version: "1.0", root: { type: "object", '
              'children: { a: { type: "$type", maximum: '
              '9007199254740993, apply: "live" } } } }',
          source: '{ a: 99999999999999999999 }',
        );
        // D-2 adds `exact_range` for the stored whole
        // number itself, so the bound violation is picked by rule.
        final issue = [
          for (final i in report.issues)
            if (i.path == '/a' && i.rule == 'maximum') i
        ].single;
        expect(issue.fix, isNull, reason: type);
        expect(report.applied, isFalse, reason: type);
        expect(
            report.issues
                .any((i) => i.path == '/a' && i.rule == 'exact_range'),
            isTrue,
            reason: '$type: the stored whole number is a range violation too');
      }
    });
  });

  group('D-2: a descriptor default obeys the same range', () {
    test('a whole-number default beyond the range is '
        'refused for `number` as it is for `int`', () {
      // The default pass and the constraint walk are one
      // rule: a descriptor whose own default the validator would
      // reject under `exact_range` is not a valid descriptor
      // (`SPEC_.md` "Compatibility sync with aiset 0.1.1: adopted engine
      // semantics", decision D-2).
      for (final type in ['int', 'number']) {
        var refused = false;
        try {
          compileDescriptor(oneChild('a',
              'type: "$type", default: 9007199254740992'));
        } on DescriptorException catch (e) {
          refused = e.code == 'INVALID_DESCRIPTOR';
        }
        expect(refused, isTrue,
            reason: '$type: the out-of-range whole-number default must be '
                'refused, not compiled into a document that cannot validate');
      }
      // A fractional default is not the range rule's subject.
      expect(
          compileDescriptor(
                  oneChild('a', 'type: "number", default: 1.5'))
              .nodeAt('/a')!
              .defaultValue,
          equals(1.5));
    });
  });

  group('C7d: a union with no null-admitting alternative reports `union`', () {
    test('the rule name is union, and the value is still refused', () {
      final compiled = compileDescriptor(oneChild(
          'u',
          'type: "union", children_options: '
          '[ { type: "int" }, { type: "string" } ]'));
      final outcome = validateDocument({'u': null}, compiled.root);
      expect(outcome.valid, isFalse, reason: 'the accept answer did not change');
      expect(outcome.issues.map((i) => '${i.rule}@${i.path}'),
          equals(['union@/u']),
          reason: 'the retired name was `nullable`');
    });

    test('a null-typed or nullable alternative still admits null', () {
      for (final options in [
        '[ { type: "null" }, { type: "int" } ]',
        '[ { type: "int" }, { type: "string", nullable: true } ]',
      ]) {
        final compiled = compileDescriptor(oneChild(
            'u', 'type: "union", children_options: $options'));
        expect(validateDocument({'u': null}, compiled.root).valid, isTrue,
            reason: options);
      }
    });

    test('a plain non-nullable node keeps reporting nullable', () {
      // The rename is scoped to the union: no other rule moved, and
      // `nullable` is still the name a scalar node answers with.
      final compiled = compileDescriptor(oneChild('a', 'type: "string"'));
      expect(
          validateDocument({'a': null}, compiled.root).issues.map((i) => i.rule),
          equals(['nullable']));
    });

    test('an empty union and a non-null union miss keep the union name',
        () {
      final compiled = compileDescriptor(
          oneChild('u', 'type: "union", children_options: [ { type: "int" } ]'));
      final outcome = validateDocument({'u': 'text'}, compiled.root);
      expect(outcome.valid, isFalse);
      expect(outcome.issues.single.rule, equals('union'));
    });
  });

  group('UNION-NULL: the union\'s own nullable flag governs a null', () {
    // `SPEC_.md` "Union null governance: the union's own `nullable` flag is
    // honored" (user decision 2026-12-07, Python-0.1.1 parity, after
    // reviewer finding P02A-02): a null at a union is admitted when the union
    // node itself declares `nullable: true`, whatever the alternatives admit,
    // and the flag is consulted BEFORE them.
    const noNullAlternative =
        'type: "union", nullable: true, children_options: '
        '[ { type: "int" }, { type: "string" } ]';

    test('a null at a nullable union is admitted with no null-admitting '
        'alternative', () {
      final compiled = compileDescriptor(oneChild('u', noNullAlternative));
      final outcome = validateDocument({'u': null}, compiled.root);
      expect(outcome.valid, isTrue,
          reason: 'the union\'s own flag admits the null');
      expect(outcome.issues, isEmpty,
          reason: 'and no `union` or `nullable` issue is left behind');
    });

    test('a non-null value at a nullable union is still decided by the '
        'alternatives', () {
      final compiled = compileDescriptor(oneChild('u', noNullAlternative));
      expect(validateDocument({'u': 7}, compiled.root).valid, isTrue,
          reason: 'an alternative matches: ordinary acceptance');
      final miss = validateDocument({'u': true}, compiled.root);
      expect(miss.valid, isFalse,
          reason: 'the flag governs null only; it never turns the union opaque');
      expect(miss.issues.map((i) => '${i.rule}@${i.path}'),
          equals(['union@/u']),
          reason: 'a non-null miss keeps the aggregated `union` name (C7d)');
    });

    test('a union WITHOUT its own flag keeps refusing null under the '
        'union name', () {
      final compiled = compileDescriptor(oneChild(
          'u', 'type: "union", children_options: [ { type: "int" } ]'));
      final outcome = validateDocument({'u': null}, compiled.root);
      expect(outcome.valid, isFalse);
      expect(outcome.issues.map((i) => '${i.rule}@${i.path}'),
          equals(['union@/u']),
          reason: 'the C7d name rule survives the flag short-circuit');
    });

    test('a NON-union node keeps the plain null rule and its message', () {
      // The short-circuit is confined to the union branch: a
      // scalar that declares `nullable: true` already admitted a null
      // and still does, and one that does not still answers the
      // `nullable` rule with its own message — never the
      // union's aggregated name.
      final admitting = compileDescriptor(oneChild('a',
          'type: "string", nullable: true, min_length: 3'));
      final admitted = validateDocument({'a': null}, admitting.root);
      expect(admitted.valid, isTrue);
      expect(admitted.issues, isEmpty);

      final refusing = compileDescriptor(oneChild('a', 'type: "string"'));
      final refused = validateDocument({'a': null}, refusing.root);
      expect(refused.valid, isFalse);
      expect(refused.issues.single.rule, equals('nullable'),
          reason: 'the rule name is unchanged for a non-union node');
      expect(refused.issues.single.message, equals('Value must not be null'),
          reason: 'and so is the message');
      expect(refused.issues.single.path, equals('/a'));

      // A `null`-typed node admits null without declaring the flag.
      expect(
          validateDocument({'a': null},
                  compileDescriptor(oneChild('a', 'type: "null"')).root)
              .valid,
          isTrue);
    });

    test('an array governed by alternatives reports the union miss at '
        'the item, exactly as the reference does', () {
      // This is the one place the Dart order differs from the Python
      // order (`validate_value` consults the flag before dispatching a
      // union), and the pin records WHY the difference is inert:
      // `_validateArray` calls `_validateUnion` directly, so the
      // `union` item issue is unreachable from the node's own
      // null rule — which is also what the reference's `_validate_union`
      // answers (it never consults the array's flag either; verified
      // against `src/aiset/validator.py` at `294f3db`).
      final compiled = compileDescriptor(oneChild(
          'u',
          'type: "array", nullable: true, children_options: '
          '[ { type: "int" }, { type: "string" } ]'));
      final outcome = validateDocument({'u': [null]}, compiled.root);
      expect(outcome.valid, isFalse);
      expect(outcome.issues.map((i) => '${i.rule}@${i.path}'),
          equals(['union@/u/0']),
          reason: 'the flag governs the array value, never its items');
      expect(validateDocument({'u': null}, compiled.root).valid, isTrue,
          reason: 'the flag still admits a null AT the array node itself');
    });

    test('the compile→validate pair is self-consistent for a '
        'nullable union with a null default', () {
      // The self-contradiction the requirement removes: the
      // descriptor-default check (`compile.dart` `_defaultSatisfies`) honors the
      // union's flag, so this descriptor COMPILES — while its own default used
      // to fail validation, both through the explicit stored null and
      // through the effective view that materializes the default.
      final compiled = compileDescriptor(oneChild(
          'u', 'type: "union", nullable: true, default: null, '
              'children_options: [ { type: "int" }, { type: "string" } ]'));
      expect(compiled.nodeAt('/u')!.hasDefault, isTrue);
      expect(compiled.nodeAt('/u')!.defaultValue, isNull);
      expect(validateDocument({'u': null}, compiled.root).valid, isTrue,
          reason: 'the stored form of the descriptor\'s own default');
      final effective =
          buildEffective(<String, Object?>{}, compiled.root, const Resolver());
      expect(effective.value, equals({'u': null}),
          reason: 'the default materializes into the effective tree');
      expect(validateDocument(effective.value, compiled.root).valid, isTrue,
          reason: 'and that effective view validates: the contradiction is gone');
    });
  });

  group('D-3: depth overflow is a pre-write `operation` veto', () {
    // The ratified rule (`SPEC_.md` "adopted engine semantics"): a write
    // whose candidate exceeds the structural depth limit is refused
    // BEFORE the splice as rule `operation` at the operation's
    // governed container — not as a post-splice `max_depth`
    // issue at the deep path. The validator keeps `max_depth` for
    // whole-document checks; only the write-path reporting moves.
    const depthDoc = 'depth';
    const depthDescriptor = '{ descriptor_version: "1.0", root: '
        '{ type: "object", children: { obj: { type: "object",'
        ' additional_children: { type: "any" } } } } }';
    const initial = '{ obj: { a: "b" } }';

    // Mirrors the ratified corpus case `rej_limit_depth`:
    // `max_depth: 3` and a value whose deepest new
    // position lands at absolute depth 4.
    Future<(AisetWriteResult, AisetMemoryStorage)> overDeepWrite() async {
      final storage = AisetMemoryStorage(initialText: initial);
      final service = AisetService(limits: const Limits(maxDepth: 3))
        ..register(AisetDocumentRegistration(
          documentId: depthDoc,
          storage: storage,
          descriptorSource: depthDescriptor,
        ));
      final pair = (await service.load(depthDoc, principal: Principal.demo()))
          .revisionPair;
      final result = await service.applyOperations(
        depthDoc,
        [
          AisetOperation(
              kind: AisetOperationKind.set,
              path: '/obj',
              valueText: '{ a: { b: { c: "1" } } }'),
        ],
        expected: pair,
        principal: Principal.demo(),
      );
      return (result, storage);
    }

    test('the veto reports `operation` at the container and stores nothing',
        () async {
      final (result, storage) = await overDeepWrite();
      expect(result.stored, isFalse);
      expect(result.failure?.code, equals('VALIDATION_ERROR'));
      expect(
          result.issues.map((i) => '${i.rule}@${i.path}'),
          equals(['operation@/obj']),
          reason: 'the retired shape reported max_depth@/obj/a/b/c');
      expect(result.issues.any((i) => i.rule == 'max_depth'), isFalse,
          reason: 'the write path must not report the validator rule');
      expect(storage.text, equals(initial),
          reason: 'a pre-commit refusal leaves the source byte-identical');
    });

    test('the dry run reports the same veto shape', () async {
      final storage = AisetMemoryStorage(initialText: initial);
      final service = AisetService(limits: const Limits(maxDepth: 2))
        ..register(AisetDocumentRegistration(
          documentId: depthDoc,
          storage: storage,
          descriptorSource: depthDescriptor,
        ));
      final pair =
          (await service.load(depthDoc, principal: Principal.demo())).revisionPair;
      final result = await service.applyOperations(
        depthDoc,
        [
          AisetOperation(
              kind: AisetOperationKind.set,
              path: '/obj',
              valueText: '{ a: { b: { c: "1" } } }'),
        ],
        expected: pair,
        principal: Principal.demo(),
        dryRun: true,
      );
      expect(result.issues.map((i) => '${i.rule}@${i.path}'),
          equals(['operation@/obj']));
      expect(storage.text, equals(initial));
    });

    test('a write at the limit still stores; the veto only refuses overflow',
        () async {
      final storage = AisetMemoryStorage(initialText: initial);
      final service = AisetService(limits: const Limits(maxDepth: 3))
        ..register(AisetDocumentRegistration(
          documentId: depthDoc,
          storage: storage,
          descriptorSource: depthDescriptor,
        ));
      final pair =
          (await service.load(depthDoc, principal: Principal.demo())).revisionPair;
      final result = await service.applyOperations(
        depthDoc,
        [
          AisetOperation(
              kind: AisetOperationKind.set, path: '/obj', valueText: '{ a: { b: "c" } }'),
        ],
        expected: pair,
        principal: Principal.demo(),
      );
      expect(result.stored, isTrue,
          reason: 'the deepest new position is /obj/a/b at depth 3 = the '
              'limit; only one further is over');
    });

    test('the validator keeps reporting max_depth for whole-document checks',
        () {
      // D-3 moves ONLY the write-path reporting; the resource-limit
      // rule the validator and the corpus pin stays.
      final compiled = compileDescriptor(depthDescriptor);
      final outcome = validateDocument({
        'obj': {
          'a': {
            'b': {'c': 'deep'},
          }
        }
      }, compiled.root, limits: const Limits(maxDepth: 2));
      expect(
          outcome.issues.map((i) => '${i.rule}@${i.path}'),
          contains('max_depth@/obj/a/b'),
          reason: 'the whole-document walk still names the over-deep node '
              '(/obj/a/b is the first container past the limit of 2)');
    });
  });

  group('D-5: an absent read_only child is creatable and reports edit:true',
      () {    // The ratified rule (`SPEC_.md` "adopted engine semantics",
    // D-5): `read_only` means immutable once PRESENT. The write
    // gate accepts initializing a declared-absent `read_only`
    // child (its refusal requires `addressesNode`), and
    // the tree capability now says so too — the retired F-V2C-4
    // hint said `edit:false` while the gate let the write through.
    const roDescriptor = '{ descriptor_version: "1.0", root: '
        '{ type: "object", children: { box: { type: "object",'
        ' children: { ro: { type: "string", read_only: true } } } } } }';

    Future<(AisetTreeNode, AisetService)> treeWith(String source) async {
      final service = AisetService()
        ..register(AisetDocumentRegistration(
          documentId: 'caps',
          storage: AisetMemoryStorage(initialText: source),
          descriptorSource: roDescriptor,
        ));
      final root = await service.getTree('caps',
          principal: Principal.demo());
      return (root, service);
    }

    test('the ABSENT child reports edit:true and agrees with the gate',
        () async {
      final (root, service) = await treeWith('{ box: { } }');
      final row = rowAt(root, '/box/ro')!;
      expect(row.exists, isFalse);
      expect(row.capabilities.edit, isTrue,
          reason: 'the retired split reported edit:false here');
      // The agreement side: the write gate really does
      // accept the creation, so the hint and the
      // operation cannot drift apart again.
      final pair =
          (await service.load('caps', principal: Principal.demo())).revisionPair;
      final result = await service.applyOperations(
        'caps',
        [
          AisetOperation(
              kind: AisetOperationKind.set, path: '/box/ro', valueText: '"x"'),
        ],
        expected: pair,
        principal: Principal.demo(),
      );
      expect(result.stored, isTrue,
          reason: 'the gate creates the absent read_only slot; the '
              'capability row promised exactly this');
    });

    test('the PRESENT child keeps edit:false, and the gate refuses too',
        () async {
      final (root, service) = await treeWith('{ box: { ro: "x" } }');
      final row = rowAt(root, '/box/ro')!;
      expect(row.exists, isTrue);
      expect(row.capabilities.edit, isFalse,
          reason: 'immutable once present is the ratified reading');
      final pair =
          (await service.load('caps', principal: Principal.demo())).revisionPair;
      final result = await service.applyOperations(
        'caps',
        [
          AisetOperation(
              kind: AisetOperationKind.set, path: '/box/ro', valueText: '"y"'),
        ],
        expected: pair,
        principal: Principal.demo(),
      );
      expect(result.stored, isFalse);
      expect(result.failure?.code, equals('FORBIDDEN'));
    });

    test('a `const` child changes nothing: absent AND present stay '
        'edit:false (the gate refuses both)', () async {
      // The D-5 rule is scoped to `read_only`; the `const`
      // conjunction of _authorizeWrite is the mirror
      // image (refused while ABSENT), so the capability
      // must keep the constant `edit:false` either way.
      const constDescriptor = '{ descriptor_version: "1.0", root: '
          '{ type: "object", children: { c: { type: "string", const: "k" } } } }';
      final service = AisetService()
        ..register(AisetDocumentRegistration(
          documentId: 'caps',
          storage: AisetMemoryStorage(initialText: '{ }'),
          descriptorSource: constDescriptor,
        ));
      final root = await service.getTree('caps',
          principal: Principal.demo());
      final row = rowAt(root, '/c')!;
      expect(row.capabilities.edit, isFalse,
          reason: 'an ABSENT `const` is the gate\'s refusal, not a '
              'creatable slot — D-5 moved only the read_only half');
    });
  });

  group('C7h: provenance records every contributing reference', () {
    // The emission rule aiset 0.1.1 fixed and this product adopted
    // (`SPEC_.md` "adopted engine semantics", C7h; Python
    // `resolver.py:_record_contributors`): a single reference keeps the
    // `{kind, variable[, source]}` shape (with `source` omitted for the
    // plain environment); a multi-reference value carries
    // `variables` as `{name, source}` RECORDS, one per occurrence in
    // text order — repeats included — plus the level `source` of the
    // highest-precedence contributor, and NO singular `variable`.
    const envDescriptor = '{ descriptor_version: "1.0", root: '
        '{ type: "object", additional_children: '
        '{ type: "string", env: { allowed: true } } } }';

    Map<String, Object?> provenanceFor(String text, Resolver resolver) {
      final compiled = compileDescriptor(envDescriptor);
      final result = buildEffective({
        'v': text
      }, compiled.root, resolver);
      return result.provenance['/v']!.toMap();
    }

    test('a repeated variable contributes one record per occurrence', () {
      // The corpus case text_repeated_placeholder (`${V}/${V}`):
      // the ratified record shape.
      expect(
          provenanceFor(r'${V}/${V}', const Resolver(environment: {'V': 'x'})),
          equals({
            'kind': 'environment',
            'variables': [
              {'name': 'V', 'source': 'env'},
              {'name': 'V', 'source': 'env'},
            ],
            'source': 'env',
          }));
    });

    test('distinct references record their own sources and the '
        'strongest one wins the level', () {
      expect(
          provenanceFor(
              r'${A}-${B}',
              const Resolver(overrides: {'A': '1'}, environment: {'B': '2'})),
          equals({
            'kind': 'environment',
            'variables': [
              {'name': 'A', 'source': 'override'},
              {'name': 'B', 'source': 'env'},
            ],
            'source': 'override',
          }));
    });

    test('a single reference keeps the back-compatible `variable` shape', () {
      // Python 0.1.1 KEEPS the singular `variable` for one
      // contributor — and omits `source` only for the plain environment.
      expect(provenanceFor(r'${V}', const Resolver(environment: {'V': 'x'})),
          equals({'kind': 'environment', 'variable': 'V'}));
      expect(
          provenanceFor(r'${V}', const Resolver(overrides: {'V': 'x'})),
          equals({'kind': 'environment', 'variable': 'V', 'source': 'override'}));
    });

    test('the multi shape has no singular `variable` key', () {
      // The retired Dart shape carried BOTH `variable` and a
      // plain name list; the ratified rule is records + no
      // singular, so a host reading the wire sees exactly what
      // the Python backend writes.
      final entry = provenanceFor(
          r'${A}${B}', const Resolver(environment: {'A': '1', 'B': '2'}));
      expect(entry.containsKey('variable'), isFalse);
      expect(entry['variables'], isA<List<Object?>>());
    });
  });

  group('D-4: the union drift-drop divergence stays refused (registered)', () {
    // NOT an adoption — the deliberate divergence the user ratified
    // (`SPEC_.md` "Compatibility sync with aiset 0.1.1: deliberate
    // divergence on union drift-drop", decision D-4). aiset
    // 0.1.1 stores a `drop` of an undeclared (drift) key inside
    // a `union` whose NON-ACTIVE alternative is
    // `read_only`/`const`; this product keeps the committed
    // baseline's FORBIDDEN: a protection fence of ANY
    // alternative of the governed node protects that subtree
    // (the same both-sides reading the ratified import
    // boundary rule takes). The unit pin
    // below is the hermetic counterpart of the corpus case
    // `op_drop_union_drifted_key`, whose
    // registered-divergence correction is the same answer.
    const driftDescriptor = '{ descriptor_version: "1.0", root: '
        '{ type: "object", children: { uni: { type: "union", apply: "restart", '
        'children_options: [ '
        '{ type: "object", children: { a: { type: "int" } } }, '
        '{ type: "object", read_only: true, children: { b: { type: "int" } } } '
        '] } } } }';

    Future<AisetWriteResult> dropDrift(String stored,
        {String pointer = '/uni/junk'}) async {
      final service = AisetService()
        ..register(AisetDocumentRegistration(
          documentId: 'drift',
          storage: AisetMemoryStorage(initialText: stored),
          descriptorSource: driftDescriptor,
        ));
      final pair =
          (await service.load('drift', principal: Principal.demo())).revisionPair;
      return service.applyOperations(
        'drift',
        [AisetOperation(kind: AisetOperationKind.drop, path: pointer)],
        expected: pair,
        principal: Principal.demo(),
      );
    }

    test('a drift key under a union with a read_only alternative is '
        'FORBIDDEN, and nothing is written', () async {
      final result = await dropDrift('{ uni: { a: 1, junk: 2 } }');
      expect(result.stored, isFalse,
          reason: '0.1.1 stores this write; the ratified divergence '
              'keeps the refusal');
      expect(result.failure?.code, equals('FORBIDDEN'));
    });

    test('the same drop under an UNPROTECTED union still stores', () async {
      // The non-vacuity half: the refusal above is the
      // alternative's fence, not a general `drop` ban. A
      // union whose alternatives are all writable accepts the
      // identical operation shape.
    const openDescriptor = '{ descriptor_version: "1.0", root: '
        '{ type: "object", children: { uni: { type: "union", apply: "restart", '
        'children_options: [ '
        '{ type: "object", children: { a: { type: "int" } } }, '
        '{ type: "object", children: { b: { type: "int" } } } '
        '] } } } }';
      final service = AisetService()
        ..register(AisetDocumentRegistration(
          documentId: 'drift',
          storage: AisetMemoryStorage(initialText: '{ uni: { a: 1, junk: 2 } }'),
          descriptorSource: openDescriptor,
        ));
      final pair =
          (await service.load('drift', principal: Principal.demo())).revisionPair;
      final result = await service.applyOperations(
        'drift',
        [const AisetOperation(kind: AisetOperationKind.drop, path: '/uni/junk')],
        expected: pair,
        principal: Principal.demo(),
      );
      expect(result.stored, isTrue,
          reason: 'without the fence the drop is the ordinary repair');
    });
  });
}
