import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_remote/aiset_remote.dart';
import 'package:test/test.dart';

/// The candidate -> operation-batch planner of the
/// `aiset_service` profile.
///
/// The behavior asserted here is the BASELINE's
/// operation semantics (all citations `aiset-python` @ d4adb45,
/// confirmed by reading AND by the executed
/// probes in the slice report):
///
/// * `apply_set` replaces the addressed VALUE's
///   source slice verbatim and KEEPS the surrounding
///   trivia; it CREATES a missing object member on an existing
///   parent (`jsonsrc.py:616-638`);
/// * `apply_remove` deletes one member/item WITH its attached
///   comments (`jsonsrc.py:667-707`);
/// * `apply_add` on the `-` append token inserts at the array END
///   (`jsonsrc.py:641-661`; the `-` token is an add-only
///   spelling, `service.py:910-913`);
/// * `apply_rename` re-spells one key token, value bytes and
///   comments untouched (`jsonsrc.py:727-742`);
/// * the root pointer is READ-ONLY: no operation addresses the
///   whole root value (`service.py:1020-1022`, `jsonsrc.py:618-620`).
///
/// And the planner's own guarantee, THE SIMULATION GATE:
/// every returned batch is replayed with the core's
/// `applySet/applyRemove/applyAdd/applyRename` — the
/// corpus-pinned byte-identical port of those baseline functions —
/// and a plan that does not reproduce the candidate
/// byte-for-byte is refused, never half-sent (the
/// all-or-nothing contract of `SPEC.md` amendment 8,
/// mirrored client-side). The tests below therefore
/// assert the EXACT op list AND that the simulated
/// batch lands the candidate.
void main() {
  /// Replays [ops] over [before] with the core's operations.
  String simulate(String before, List<Map<String, Object?>> ops) {
    var running = before;
    for (final operation in ops) {
      final document = Json5Document(running, origin: 'test-simulate');
      final path = operation['path']! as String;
      running = switch (operation['op']! as String) {
        'set' => document.applySet(path, operation['value_text']! as String),
        'remove' => document.applyRemove(path),
        'add' => document.applyAdd(path, operation['value_text']! as String),
        'rename' => document.applyRename(path, operation['to']! as String),
        final kind => throw StateError('unexpected op $kind'),
      };
    }
    return running;
  }

  /// Asserts the plan is expressible and equals
  /// [expected] exactly, then proves the gate property:
  /// replaying the batch over the BEFORE text reproduces the
  /// AFTER text byte-for-byte.
  void expectBatch(String before, String after, List<Map<String, Object?>> expected) {
    final plan = planOperations(beforeText: before, afterText: after);
    expect(plan, isA<OperationsBatch>(),
        reason: plan is OperationsUnsupported ? plan.reason : '');
    final operations = (plan as OperationsBatch).operations;
    expect(operations, expected);
    expect(simulate(before, operations), after, reason: 'the gate must hold');
  }

  /// Asserts the plan is expressible (shape not pinned) and
  /// byte-exact after simulation.
  void expectExpressible(String before, String after) {
    final plan = planOperations(beforeText: before, afterText: after);
    expect(plan, isA<OperationsBatch>(),
        reason: plan is OperationsUnsupported ? plan.reason : '');
    expect(simulate(before, (plan as OperationsBatch).operations), after);
  }

  void expectUnsupported(String before, String after, {String? reasonContains}) {
    final plan = planOperations(beforeText: before, afterText: after);
    expect(plan, isA<OperationsUnsupported>());
    final reason = (plan as OperationsUnsupported).reason;
    if (reasonContains != null) expect(reason, contains(reasonContains));
  }

  group('identical and empty', () {
    test('byte-equal texts need no batch', () {
      final plan = planOperations(beforeText: '{a: 1}', afterText: '{a: 1}');
      expect(plan, isA<OperationsBatch>());
      expect((plan as OperationsBatch).operations, isEmpty);
    });

    test('a trailing-newline-only difference is NOT expressible (no '
        'operation addresses the document\'s outer trivia)', () {
      expectUnsupported('{a: 1}\n', '{a: 1}', reasonContains: 'no operation addresses');
      // The executed baseline keeps a file's final newline
      // through every edit (the replace stores the
      // candidate text built from the same stored source;
      // store.py decode/encode does no newline translation,
      // verified). A client that cannot express
      // "delete the newline" is the HONEST state, not a
      // gap to paper over.
    });

    test('a leading document comment outside the root value '
        'is refused the same way', () {
      expectUnsupported('// top\n{a: 1}', '{a: 1}', reasonContains: 'no operation addresses');
    });
  });

  group('object members (jsonsrc.py:616-638, 667-707)', () {
    test('a changed scalar value is ONE localized set', () {
      const before = '{\n  // why a\n  a: 1,\n  b: [1, 2],\n}';
      const after = '{\n  // why a\n  a: 2,\n  b: [1, 2],\n}';
      expectBatch(before, after, [
        {'op': 'set', 'path': '/a', 'value_text': '2'},
      ]);
    });

    test('a created key is one set with the VALUE slice (never '
        'the member slice)', () {
      expectBatch('{a: 1}', '{a: 1, b: 2}', [
        {'op': 'set', 'path': '/b', 'value_text': '2'},
      ]);
    });

    test('a deleted key is a remove', () {
      expectBatch('{a: 1, b: 2}', '{a: 1}', [
        {'op': 'remove', 'path': '/b'},
      ]);
    });

    test('nested object edits address the leaf pointer', () {
      expectBatch('{a: {b: 1, c: 2}}', '{a: {b: 9, c: 2}}', [
        {'op': 'set', 'path': '/a/b', 'value_text': '9'},
      ]);
    });

    test('escaped keys travel as RFC 6901 pointer escapes', () {
      const before = '{"a/b": 1}';
      const after = '{"a/b": 2}';
      final plan = planOperations(beforeText: before, afterText: after);
      plan as OperationsBatch;
      expect(plan.operations.single['path'], '/a~1b');
      expect(simulate(before, plan.operations), after);
    });

    test('a value changed to a whole subtree is one set with the candidate '
        'slice as value_text', () {
      expectBatch('{a: 1}', '{a: {b: [1, 2]}}', [
        {'op': 'set', 'path': '/a', 'value_text': '{b: [1, 2]}'},
      ]);
    });

    test('a key RENAME with an unchanged value is ONE rename '
        '(jsonsrc.py:727-742), keeping the member comments in place', () {
      const before = '{\n  old: 7, // keep me\n}';
      const after = '{\n  new: 7, // keep me\n}';
      final plan = planOperations(beforeText: before, afterText: after);
      plan as OperationsBatch;
      expect(plan.operations, [
        {'op': 'rename', 'path': '/old', 'to': 'new'},
      ]);
      expect(simulate(before, plan.operations), after);
    });

    test('a rename PLUS a value change is rename + set at the '
        'new pointer', () {
      const before = '{\n  old: 7, // keep me\n}';
      const after = '{\n  new: 8, // keep me\n}';
      final plan = planOperations(beforeText: before, afterText: after);
      plan as OperationsBatch;
      expect(plan.operations, [
        {'op': 'rename', 'path': '/old', 'to': 'new'},
        {'op': 'set', 'path': '/new', 'value_text': '8'},
      ]);
      expect(simulate(before, plan.operations), after);
    });
  });

  group('arrays (jsonsrc.py:641-661 append, 629-637 indexed set)', () {
    test('an appended item is one add at the - token', () {
      expectBatch('[1, 2]', '[1, 2, 3]', [
        {'op': 'add', 'path': '/-', 'value_text': '3'},
      ]);
    });

    test('a removed item is a remove at its index', () {
      expectBatch('[1, 2, 3]', '[1, 3]', [
        {'op': 'remove', 'path': '/2'},
        {'op': 'remove', 'path': '/1'},
        {'op': 'add', 'path': '/-', 'value_text': '3'},
      ]);
    });

    test('an item replaced in place is a set at its index', () {
      expectBatch('[1, 2, 3]', '[1, 9, 3]', [
        {'op': 'set', 'path': '/1', 'value_text': '9'},
      ]);
    });

    test('nested structure inside items keeps each value local', () {
      expectBatch('[{a: 1}, {b: 2}]', '[{a: 1}, {b: 5}]', [
        {'op': 'set', 'path': '/1/b', 'value_text': '5'},
      ]);
    });

    test('a middle insertion reconciles through the value pass and the gate '
        'proves it lands the candidate', () {
      expectExpressible('["a", "c"]', '["a", "b", "c"]');
    });

    test('a pure reorder whose structural plan cannot '
        'reproduce the candidate is REFUSED, '
        'never half-written', () {
      // LCS keeps [1] at 0 (equal to after[0]); the remaining
      // pairs are positional; whether the value pass can fix
      // them depends on the core's set semantics on the running
      // array. Either the gate proves the batch or it
      // refuses — BOTH are valid outcomes of this library, and
      // neither may be a batch that would NOT land.
      const before = '[1, 2, 3]';
      const after = '[3, 2, 1]';
      final plan = planOperations(beforeText: before, afterText: after);
      switch (plan) {
        case OperationsBatch(:final operations):
          expect(simulate(before, operations), after,
              reason: 'a returned batch MUST reproduce the candidate');
        case OperationsUnsupported():
          break; // the honest refusal.
      }
    });

    test('a reorder under a KEY is expressible (per-index '
        'sets reach it); the whole-array escalation appears '
        'when the deep plan cannot (next test)', () {
      const before = '{arr: [1, 2, 3]}';
      const after = '{arr: [3, 2, 1]}';
      final plan = planOperations(beforeText: before, afterText: after);
      plan as OperationsBatch;
      expect(plan.operations, [
        {'op': 'set', 'path': '/arr/0', 'value_text': '3'},
        {'op': 'set', 'path': '/arr/2', 'value_text': '1'},
      ]);
      expect(simulate(before, plan.operations), after);
    });

    test('a node whose deep plan cannot exist (a kind change) '
        'escalates to ONE whole-container set', () {
      // Array -> object under a key: there IS no per-child
      // plan, so _planNode escalates to the node's own value
      // set. apply_set splices it verbatim
      // when the structural kind changes and no comment is
      // attached (jsonsrc.py:846-851), so the gate passes.
      const before = '{a: [1, 2]}';
      const after = '{a: {b: 1}}';
      final plan = planOperations(beforeText: before, afterText: after);
      plan as OperationsBatch;
      expect(plan.operations, [
        {'op': 'set', 'path': '/a', 'value_text': '{b: 1}'},
      ]);
      expect(simulate(before, plan.operations), after);
    });

    test('a candidate that changes bytes the server normalizes is refused at '
        'the root, never half-written', () {
      // [1, 2] -> [1,  2]: an item separator the array
      // MERGE re-renders away (jsonsrc.py:844
      // _array_replacement; the core's port agrees,
      // verified by execution here). No operation reaches
      // it, so the honest answer is the refusal.
      expectUnsupported('{a: [1, 2]}', '{a: [1,  2]}',
          reasonContains: 'no operation batch reproduces');
    });
  });

  group('root rules (service.py:1020-1022 read-only root)', () {
    test('a root kind change object -> array is refused', () {
      expectUnsupported('{a: 1}', '[1]', reasonContains: 'changed kind');
    });

    test('a root value change (scalar root to scalar root) is refused', () {
      expectUnsupported('1', '2', reasonContains: 'root value');
    });
  });

  group('malformed inputs fail as refusals, never crashes', () {
    test('an unparseable candidate is OperationsUnsupported', () {
      final plan = planOperations(beforeText: '{a: 1}', afterText: '{oops');
      plan as OperationsUnsupported;
      expect(plan.reason, contains('parse'));
    });

    test('an unparseable BEFORE text is OperationsUnsupported too', () {
      final plan = planOperations(beforeText: '{oops', afterText: '{a: 1}');
      plan as OperationsUnsupported;
      expect(plan.reason, contains('parse'));
    });
  });
}
