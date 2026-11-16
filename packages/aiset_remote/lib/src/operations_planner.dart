/// Client-side staging of a whole-document candidate into the
/// baseline's operation batch, for the `aiset_service` profile.
///
/// WHY THIS EXISTS (executed-baseline facts, d4adb45):
/// the smart server has NO whole-document write. `POST /value` at
/// the root pointer answers `read_only`
/// (`service.py:1020-1022` `_prepare`: `if path == "": return
/// state.text, [ValueIssue(path, "read_only", "The root pointer is
/// read-only in v1")]`), and `jsonsrc.py:618-620` `apply_set`
/// raises `PathError` for the empty pointer. `POST /operations`
/// accepts only the staged operation kinds, applied SEQUENTIALLY
/// to one candidate text (`service.py:836-886`
/// `_apply_to_candidate`), and the batch is saved by one write or
/// not at all (`SPEC.md` amendment 8; executed: a refused batch
/// leaves the file bytes unchanged). So the port's
/// `compareAndSwap(expectedRevision, sourceText)` must be
/// expressed AS an operation batch, and this module is that
/// translation.
///
/// THE UNIT A BATCH CAN ADDRESS:
/// a stored node's VALUE bytes — its `value_text` slice
/// (`jsonsrc.py:572-588` `source_of`), which is exactly what
/// `apply_set` replaces (`jsonsrc.py:616-638`). Wrapper trivia
/// (object key spelling, member/item comments and
/// separators) moves only with the structural
/// operations: `remove` deletes the line range WITH the
/// item's attached comments (`jsonsrc.py:667-707`; executed:
/// removing the middle of `[1, 2, 3]` yields `[1,3]` —
/// the absorbed separator is baseline behavior, not a Dart
/// invention), `add` with the `-` token appends at the
/// container end (`jsonsrc.py:641-661`; legal even
/// when the container is the document ROOT — `/-`
/// addresses the root array itself and `_check_operation`
/// resolves the append pointer to its parent,
/// `service.py:910-918`), and `rename` re-spells one key
/// token keeping value and comments (`jsonsrc.py:727-742`).
/// The core's `applySet/applyRemove/applyAdd/applyRename` are
/// the corpus-pinned byte-identical port of those same
/// functions (stage-1), which is what makes this planner's
/// SIMULATION a proof of what the baseline server would
/// store — not a wish.
///
/// THE ALGORITHM, per node (pointers node-relative; `path: ''`
/// means "replace THIS node's whole value slice", legal for
/// every node EXCEPT the document root):
///
/// * equal bytes → no operation;
/// * both objects → deletions (`remove` per lost
///   label), a `rename` when exactly one label left and one
///   appeared (plus a `set` if the value also
///   changed — the two hypotheses a local rename+edit or a
///   remove+create leave behind are TIED locally and broken by
///   the parent's verification below), creations and
///   changes by recursion;
/// * both arrays of EQUAL length → per-index recursion
///   (a differing index is addressed by an
///   existing index, `jsonsrc.py:632-634` — verified legal);
/// * both arrays of DIFFERENT length → the structural
///   plan: `remove` the lost items at DESCENDING indices (the
///   baseline pops the addressed index, verified),
///   `add` the gained items in after order on
///   `/-`, then per-index value fixes;
/// * anything else (leaf, kind change) → one `set` of the
///   candidate slice, byte-exact BY CONSTRUCTION
///   (`apply_set` splices value_text verbatim).
///
/// VERIFICATION AND ESCALATION (the correctness engine):
/// every non-root candidate subtree is SIMULATED
/// (the core's operations replayed on the node's stored
/// slice) and a plan that does not reproduce the
/// candidate subtree byte-for-byte ESCALATES to one
/// whole-node `set` — always available for a
/// non-root node and exact by construction. The
/// simulation composes: a child plan verified against the
/// child's own stored slice is valid inside the
/// parent's running text (the parent pass never
/// rewrites a child's bytes except through a
/// plan verified at that child's level), and the
/// WHOLE plan is simulated again at the root against
/// the full texts. At the root there is nothing to escalate
/// to: a root plan that fails simulation is reported
/// [OperationsUnsupported] and the adapter refuses the write —
/// the difference lives in bytes no operation on this
/// server can address (the root's own value or
/// outer trivia, or key spelling/position the
/// structural grammar re-renders differently). A candidate
/// built by `AisetService` from localized core edits
/// reproduces (both sides run the same functions on the same
/// text), so the refusal class is foreign
/// text, and the pipeline never receives a partial batch
/// (amendment 8's all-or-nothing, mirrored client-side).
library;

import 'package:aiset_core/aiset_core.dart';

/// One planned batch.
sealed class OperationsPlan {
  const OperationsPlan();
}

/// The candidate is expressible as [operations]. An EMPTY list
/// means the two texts are byte-equal and the caller commits
/// without sending a batch (the baseline refuses an empty batch:
/// `service.py:775-777` "At least one operation is required",
/// verified by execution).
final class OperationsBatch extends OperationsPlan {
  /// Wraps the batch.
  const OperationsBatch(this.operations);

  /// The wire operations, in application order. Pointers are
  /// ABSOLUTE JSON Pointers (the root dispatch already
  /// prefixes them).
  final List<Map<String, Object?>> operations;
}

/// The candidate is NOT expressible over this backend's operation
/// set. The adapter reports an honest refusal (`rejected`,
/// `UNSUPPORTED_CAPABILITY` named in the detail) and sends
/// NOTHING — never a partial batch, never a blind fallback write
/// the server does not offer.
final class OperationsUnsupported extends OperationsPlan {
  /// Wraps the refusal.
  const OperationsUnsupported(this.reason);

  /// A short, values-free reason.
  final String reason;
}

/// Plans the batch that turns [beforeText] into [afterText].
///
/// Both are complete source texts; [beforeText] MUST parse (the
/// adapter only plans after a successful read), [afterText] is
/// the pipeline's candidate and parses by construction. A parse
/// failure of either yields [OperationsUnsupported] (never a
/// crash): the adapter is not the validator.
OperationsPlan planOperations({
  required String beforeText,
  required String afterText,
}) {
  if (beforeText == afterText) return const OperationsBatch([]);
  final Json5Document before;
  final Json5Document after;
  try {
    before = Json5Document(beforeText, origin: 'remote-before');
    after = Json5Document(afterText, origin: 'remote-after');
  } on Json5SourceException catch (error) {
    return OperationsUnsupported('a document text failed to parse: ${error.message}');
  }
  final beforeRoot = before.root;
  final afterRoot = after.root;
  final List<List<Map<String, Object?>>> hypotheses;
  if (beforeRoot is ObjectNode && afterRoot is ObjectNode) {
    hypotheses = _hypothesizeObject(before, after, beforeRoot, afterRoot);
  } else if (beforeRoot is ArrayNode && afterRoot is ArrayNode) {
    hypotheses = _hypothesizeArray(before, after, beforeRoot, afterRoot);
  } else if (beforeRoot.runtimeType != afterRoot.runtimeType) {
    return OperationsUnsupported(
        'the document root changed kind (${beforeRoot.runtimeType} -> '
        '${afterRoot.runtimeType}); the baseline server refuses root-pointer '
        'writes ("The root pointer is read-only in v1"), so no operation '
        'batch can express the change');
  } else {
    return const OperationsUnsupported(
        'the root value itself changed; the baseline server refuses '
        'root-pointer writes ("The root pointer is read-only in v1"), so no '
        'operation can address the document root');
  }
  // THE ROOT GATE: no hypothesis above the root can
  // escalate, so a root plan that does not reproduce the
  // candidate is the honest refusal.
  for (final plan in hypotheses) {
    if (plan.isEmpty) {
      // The texts differ while NO operation was planned:
      // the difference lives in bytes no operation addresses
      // (outer trivia, or key spelling with an unchanged label
      // set).
      return const OperationsUnsupported(
          'the candidate differs only in bytes no operation addresses '
          '(outer document trivia or key spelling of a kept label)');
    }
    if (simulateBatch(beforeText, plan) == afterText) {
      return OperationsBatch(plan);
    }
  }
  return const OperationsUnsupported(
      'no operation batch reproduces the candidate at the document root '
      '(the root value and its outer trivia are read-only on the baseline '
      'server, and structural edits re-render container separators); a '
      'partial write would break the all-or-nothing contract of '
      'SPEC.md amendment 8');
}

// -- per-node planning (node-relative pointers) -------------------------

/// Plans one VALUE NODE and returns the chosen
/// plan in that NODE'S OWN relative pointer space; a
/// `path: ''` entry means "replace the node's whole
/// value slice" and is legal for every node EXCEPT the document
/// root (the callers embed it via [_reroot]).
///
/// The first hypothesis that reproduces the node's candidate
/// slice is taken. When NO hypothesis does, the node
/// escalates to one whole-node set — byte-exact by
/// construction (`apply_set` splices value_text verbatim over the
/// addressed slice, `jsonsrc.py:616-638`). The escalation is
/// unavailable for a node whose whole slice the caller
/// cannot replace: only the root, which the root gate
/// refuses instead.
List<Map<String, Object?>> _planNode(
  Json5Document before,
  Json5Document after,
  ValueNode beforeValue,
  ValueNode afterValue,
) {
  final beforeSlice = before.sliceOf(beforeValue);
  final afterSlice = after.sliceOf(afterValue);
  if (beforeSlice == afterSlice) return const [];
  final List<List<Map<String, Object?>>> hypotheses;
  if (beforeValue is ObjectNode && afterValue is ObjectNode) {
    hypotheses = _hypothesizeObject(before, after, beforeValue, afterValue);
  } else if (beforeValue is ArrayNode && afterValue is ArrayNode) {
    hypotheses = _hypothesizeArray(before, after, beforeValue, afterValue);
  } else {
    hypotheses = const [];
  }
  for (final plan in hypotheses) {
    if (simulateBatch(beforeSlice, plan) == afterSlice) return plan;
  }
  return [
    {'op': 'set', 'path': '', 'value_text': afterSlice},
  ];
}

/// The object-node hypotheses (node-relative pointers):
/// the plain label-wise plan, and — when exactly one
/// label left and one appeared — the RENAME
/// spelling of that swap. The caller's simulation decides
/// which reproduces the candidate bytes (rename keeps the
/// member's own comments and position; the
/// label-wise plan removes and creates at the object
/// end), so neither guess can smuggle a wrong layout
/// into a sent batch.
List<List<Map<String, Object?>>> _hypothesizeObject(
  Json5Document before,
  Json5Document after,
  ObjectNode beforeNode,
  ObjectNode afterNode,
) {
  final beforeMembers = {for (final m in beforeNode.members) m.key.label: m};
  final afterMembers = {for (final m in afterNode.members) m.key.label: m};
  final removed = [for (final label in beforeMembers.keys) if (!afterMembers.containsKey(label)) label];
  final created = [for (final label in afterMembers.keys) if (!beforeMembers.containsKey(label)) label];

  final ops = <Map<String, Object?>>[];
  // Deletions first: object keys are label-addressed, so order
  // cannot make a later op address a removed sibling.
  for (final label in removed) {
    ops.add({'op': 'remove', 'path': '/${_escapeToken(label)}'});
  }
  // Common and created keys, in AFTER order.
  for (final entry in afterMembers.entries) {
    final childPointer = '/${_escapeToken(entry.key)}';
    final beforeMember = beforeMembers[entry.key];
    if (beforeMember == null) {
      // apply_set CREATES a missing member on the parent object
      // (`jsonsrc.py:622-626` and the core's `_createMember`).
      // The VALUE slice, never the member slice:
      // apply_set's fragment is the new member's VALUE
      // (passing "key: value" would parse as a
      // double key).
      ops.add({
        'op': 'set',
        'path': childPointer,
        'value_text': after.sliceOf(entry.value.value),
      });
      continue;
    }
    ops.addAll(
        _reroot(_planNode(before, after, beforeMember.value, entry.value.value), childPointer));
  }
  if (removed.length != 1 || created.length != 1) return [ops];

  // The rename hypothesis: re-spell the key, then bring the
  // VALUE to its candidate bytes AT THE NEW POINTER
  // (a rename alone keeps the value slice; a
  // rename-plus-edit needs the follow-up set —
  // `rename` in the baseline is
  // key-token-only, `jsonsrc.py:727-742`).
  final from = removed.single;
  final to = created.single;
  final renamed = <Map<String, Object?>>[
    {'op': 'rename', 'path': '/${_escapeToken(from)}', 'to': to},
  ];
  renamed.addAll(_reroot(
      _planNode(before, after, beforeMembers[from]!.value, afterMembers[to]!.value),
      '/${_escapeToken(to)}'));
  return [ops, renamed];
}

/// The array-node hypotheses (node-relative pointers).
///
/// Equal length → per-index recursion (every
/// index already exists, `jsonsrc.py:632-634` verified).
/// Unequal length → the structural plan over the longest common
/// prefix of byte-equal items: `remove` the before-side tail
/// at DESCENDING indices (the baseline pops the addressed item with
/// its line range, `jsonsrc.py:667-707`, verified), `add` the
/// after-side tail in order on `/-` (`jsonsrc.py:641-661`), then a
/// per-index VALUE pass over the running array. Where the
/// structural plan's separators cannot match
/// (the baseline's line re-layout), the caller's
/// verification escalates to the whole-array set.
List<List<Map<String, Object?>>> _hypothesizeArray(
  Json5Document before,
  Json5Document after,
  ArrayNode beforeNode,
  ArrayNode afterNode,
) {
  final beforeItems = beforeNode.items;
  final afterItems = afterNode.items;
  final beforeSlices = [for (final item in beforeItems) before.sliceOf(item.value)];
  final afterSlices = [for (final item in afterItems) after.sliceOf(item.value)];

  if (beforeItems.length == afterItems.length) {
    final ops = <Map<String, Object?>>[];
    for (var i = 0; i < afterItems.length; i++) {
      ops.addAll(_reroot(
          _planNode(before, after, beforeItems[i].value, afterItems[i].value), '/$i'));
    }
    return [ops];
  }

  var common = 0;
  while (common < beforeSlices.length &&
      common < afterSlices.length &&
      beforeSlices[common] == afterSlices[common]) {
    common++;
  }
  final ops = <Map<String, Object?>>[];
  for (var i = beforeItems.length - 1; i >= common; i--) {
    ops.add({'op': 'remove', 'path': '/$i'});
  }
  for (var j = common; j < afterItems.length; j++) {
    ops.add({'op': 'add', 'path': '/-', 'value_text': afterSlices[j]});
  }
  // The running array after the structural phases is
  // the common prefix plus the appended tail; the value pass fixes
  // every slot whose bytes still differ from the target index.
  final running = <String>[...beforeSlices.take(common), ...afterSlices.skip(common)];
  for (var j = 0; j < afterSlices.length; j++) {
    if (running[j] == afterSlices[j]) continue;
    ops.add({'op': 'set', 'path': '/$j', 'value_text': afterSlices[j]});
    running[j] = afterSlices[j];
  }
  return [ops];
}

// -- simulation (the proof machinery) ----------------------------------------

/// Replays [ops] (node-relative pointers over the node's
/// own slice text, or absolute ones over a full document
/// text — both are plain JSON Pointers) with the
/// core's port of the baseline's `apply_*`.
/// A failing operation, an unknown kind, or a `set` at the
/// empty pointer (a whole-node replace
/// simulated against the node's OWN slice, which applySet
/// cannot address) answers `null`.
String? simulateBatch(String text, List<Map<String, Object?>> ops) {
  var running = text;
  for (final operation in ops) {
    try {
      final document = Json5Document(running, origin: 'remote-simulate');
      final path = operation['path']! as String;
      final kind = operation['op']! as String;
      if (kind == 'set' && path.isEmpty) return null;
      switch (kind) {
        case 'set':
          running = document.applySet(path, operation['value_text']! as String);
        case 'remove':
          running = document.applyRemove(path);
        case 'add':
          running = document.applyAdd(path, operation['value_text']! as String);
        case 'rename':
          running = document.applyRename(path, operation['to']! as String);
        default:
          return null;
      }
    } on Object {
      return null;
    }
  }
  return running;
}

/// Prefixes [ops]' node-relative pointers with [parent] to
/// embed them in the parent's plan; the node's OWN
/// root-pointer op (the whole-node set) becomes a
/// set at the child pointer.
List<Map<String, Object?>> _reroot(List<Map<String, Object?>> ops, String parent) {
  return [
    for (final op in ops)
      if (op['path'] == '')
        {...op, 'path': parent}
      else
        {...op, 'path': '$parent${op['path']}'},
  ];
}

/// RFC 6901 pointer-token escaping (`~` → `~0`, `/` → `~1`), the
/// same rule as the core's `escapeToken`
/// (`aiset_core/lib/src/json5/pointer.dart`; the core exports
/// only `pointerOfTokens`, which would allocate a list per
/// token).
String _escapeToken(String token) => token.replaceAll('~', '~0').replaceAll('/', '~1');
