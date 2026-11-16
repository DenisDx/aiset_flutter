part of 'aiset_editor.dart';

// The read-only presentation model of the default tree: the
// rows the widgets render, derived from PUBLIC
// surfaces only — the authorized [AisetSnapshot] (the controller's
// `snapshot`), the compiled descriptor (the controller's
// `descriptor`), the snapshot's `provenance`, `issues` and the two
// value views, and the controller's staged list +
// remembered validation. A host can build exactly this model over
// the same controller (amendment 16: "the standard UI MUST be
// built on the same public controller and binding contracts
// available to the host").
//
// HUI-09: nothing here reads storage or re-implements
// authorization. The snapshot IS the authorized view: a secret
// subtree the principal may not read is absent from
// its trees, and the snapshot's own `secret_redacted`
// issues name the redacted pointers — the ONLY secret information this
// model displays (a pointer is not a value; accepted T2C-SECR-02).

/// One row of the rendered tree: the (pointer, declared node,
/// stored value, effective value) tuple plus the presentation flags
/// derived from the descriptor and the snapshot.
@immutable
final class _NodeBinding {
  const _NodeBinding({
    required this.path,
    required this.key,
    required this.depth,
    required this.node,
    required this.stored,
    required this.effective,
    required this.inStored,
    required this.inEffective,
    required this.isContainer,
    required this.secretHiddenHere,
    required this.defaultApplied,
    required this.invalidOnDisk,
  });

  /// The JSON Pointer of this position (`''` for the root).
  final String path;

  /// The unescaped last pointer token (`''` for the root).
  final String key;

  /// The nesting depth (root = 0); drives the row indent.
  final int depth;

  /// The governing descriptor node, or `null` for an undeclared position.
  final DescriptorNode? node;

  /// The stored value at this position, placeholders kept
  /// explicit as [TemplateRef]; [resolverMissing] when the document
  /// stores nothing here.
  final Object? stored;

  /// The effective value (defaults materialized, placeholders
  /// resolved); [resolverMissing] when the view holds nothing.
  final Object? effective;

  /// Whether the stored view holds this position (map/list
  /// MEMBERSHIP, so a stored `null`/`0`/`""`/`false` IS present —
  /// `SPEC.md` amendment 2's distinctness).
  final bool inStored;

  /// Whether the effective view holds this position.
  final bool inEffective;

  /// Whether this row is an object/array/union container.
  final bool isContainer;

  /// Whether THIS row is a redaction placeholder: the position a
  /// `secret_redacted` issue of the CURRENT snapshot names for this
  /// principal. It renders the mask + label + reason and NO value
  /// text, and it is never descended into (the projection dropped
  /// its content).
  final bool secretHiddenHere;

  /// Whether the effective value here is a materialized descriptor
  /// default (the sixth leaf state of `SPEC.md` amendment 2).
  final bool defaultApplied;

  /// Whether the CURRENT snapshot itself reports an error issue at
  /// this pointer (the invalid-on-disk marker).
  final bool invalidOnDisk;

  /// Whether this row renders as an absent key: neither
  /// value view holds the position and it is not a redaction
  /// placeholder.
  bool get absent => !inStored && !inEffective && !secretHiddenHere;

  /// Whether the governing node is a secret this principal
  /// MAY read (the value is in the snapshot) — the row shows
  /// amendment 44's mask with an explicit reveal affordance
  /// instead of the hidden placeholder.
  bool get maskedSecret => !secretHiddenHere && (node?.secret ?? false);

  /// The leaf state that drives the value column
  /// (`SPEC.md` amendment 2's six distinct states).
  _LeafState get leafState {
    if (secretHiddenHere) return _LeafState.secretHidden;
    if (isContainer) return _LeafState.container;
    if (absent) return _LeafState.absent;
    if (stored is TemplateRef || effective is TemplateRef) return _LeafState.template;
    if (defaultApplied && !inStored) return _LeafState.defaulted;
    final value = inEffective ? effective : stored;
    if (value == null) return _LeafState.explicitNull;
    if (value == false) return _LeafState.falseValue;
    if (value == 0) return _LeafState.zero;
    if (value == '') return _LeafState.emptyString;
    return _LeafState.storedValue;
  }
}

/// The display vocabulary of a leaf position — the six states of
/// `SPEC.md` amendment 2 plus the container and hidden-secret
/// treatments. Each renders a DISTINCT text.
enum _LeafState {
  /// Absent key (the document stores nothing and no default applies).
  absent,

  /// A stored explicit `null`.
  explicitNull,

  /// A stored `false` — distinct from absence and from null.
  falseValue,

  /// A stored `0` — distinct from absence and from null.
  zero,

  /// A stored empty string — distinct from absence.
  emptyString,

  /// A materialized descriptor default (the stored document holds
  /// nothing here).
  defaulted,

  /// A stored value.
  storedValue,

  /// A placeholder template value.
  template,

  /// An object/array/union container.
  container,

  /// A secret position withheld from the current principal
  /// (`SPEC_.md` amendment 44's read gate).
  secretHidden,
}

/// The tree model: every reachable row by pointer, in document
/// order.
@immutable
final class _TreeModel {
  const _TreeModel(this.rowsByKey, this.order);

  /// Every reachable row (collapsed rows included), by pointer.
  final Map<String, _NodeBinding> rowsByKey;

  /// The pointers of [rowsByKey] in document order.
  final List<String> order;

  _NodeBinding? operator [](String path) => rowsByKey[path];
}

/// The visible pointer list: the rows of [model] whose every
/// container ancestor — the root included — is in
/// [openContainers]. The root row itself is always rendered; it
/// being open or closed decides its children. Ancestors
/// are taken textually, so escaped tokens survive the walk.
List<String> _visibleOrder(_TreeModel model, Set<String> openContainers) {
  final out = <String>[];
  for (final path in model.order) {
    if (path.isEmpty) {
      out.add(path);
      continue;
    }
    var visible = openContainers.contains('');
    var ancestor = parentPointerText(path);
    while (visible && ancestor.isNotEmpty) {
      if (model.rowsByKey.containsKey(ancestor) && !openContainers.contains(ancestor)) {
        visible = false;
      }
      ancestor = parentPointerText(ancestor);
    }
    if (visible) out.add(path);
  }
  return out;
}

// -- the tree walk -------------------------------------------------------------

/// Joins the authorized value views and the descriptor into
/// renderable rows.
///
/// WHY THIS WALKER EXISTS (documented core gap, the
/// slice-3a note "no tree→pointer walker"): `aiset_core` exposes
/// the authorized trees ([AisetSnapshot.storedTree] /
/// [AisetSnapshot.effectiveTree]) and the descriptor node tree
/// (`CompiledDescriptor.nodeAt`), but no public API that joins
/// them into a tree. The gap is resolved HERE, in the widget layer,
/// positionally over the public API; `aiset_core` is not modified.
///
/// Positions come from three sources, merged in document order:
///
///  * the effective view — defaults materialized, so it carries
///    every position the view can show with a value;
///  * the stored view — positions the document stores (including
///    placeholder values, which the effective view resolves, and
///    keys no default covers);
///  * the descriptor — every declared child key of a reached
///    container. With [showAbsent] the declared-but-absent children
///    get rows too (the amendment 15 "absent-keys view"). The flag
///    grants no read: a withheld secret is not resurrected (its
///    content is in no view), and the redaction PLACEHOLDER rows
///    come from the snapshot's own `secret_redacted` issues — which
///    the service built for THIS principal — never from the flag or
///    the descriptor alone.
///
/// An undeclared key inside an open object is rendered (document
/// truth) but never DESCENDED into — the same governance pruning the
/// controller's search applies. An empty map/list in a view
/// means "no children"; a MISSING position is not a container
/// and never walks.
_TreeModel _buildTreeModel({
  required AisetSnapshot snapshot,
  required CompiledDescriptor descriptor,
  required bool showAbsent,
}) {
  final redacted = {
    for (final issue in snapshot.issues)
      if (issue.rule == 'secret_redacted') issue.path,
  };
  final rows = <String, _NodeBinding>{};
  final order = <String>[];

  void visit(String path, String key, int depth, Object? stored, Object? effective,
      {required bool storedPresent, required bool effectivePresent}) {
    final node = descriptor.nodeAt(path);
    final hidden = redacted.contains(path);
    final binding = _bind(
      snapshot: snapshot,
      path: path,
      key: key,
      depth: depth,
      node: node,
      stored: stored,
      effective: effective,
      storedPresent: storedPresent,
      effectivePresent: effectivePresent,
      hidden: hidden,
    );
    rows[path] = binding;
    order.add(path);
    if (hidden || !binding.isContainer) return;
    for (final child in _childPositions(
      path: path,
      node: node,
      stored: stored,
      effective: effective,
      storedPresent: storedPresent,
      effectivePresent: effectivePresent,
      descriptor: descriptor,
      showAbsent: showAbsent,
      redacted: redacted,
    )) {
      visit(child.path, child.key, depth + 1, child.stored, child.effective,
          storedPresent: child.storedPresent, effectivePresent: child.effectivePresent);
    }
  }

  visit('', '', 0, snapshot.storedTree, snapshot.effectiveTree,
      storedPresent: !isMissing(snapshot.storedTree),
      effectivePresent: !isMissing(snapshot.effectiveTree));

  // Redaction placeholders whose PARENT row is visible
  // but whose own position is in no view (the projection
  // dropped it): render the hidden row at its
  // pointer. The fully-withheld-ROOT case needs no pass here — its
  // report addresses `''`, which the visit above already
  // attached as a hidden leaf. A redaction
  // nested under another redaction has a
  // hidden ancestor and stays unrendered: the outermost
  // report is the honest one.
  final pending = redacted.difference(rows.keys.toSet());
  var progressed = true;
  while (pending.isNotEmpty && progressed) {
    progressed = false;
    for (final path in pending.toList()) {
      final parent = parentPointerText(path);
      if (parent == path || !rows.containsKey(parent)) continue;
      rows[path] = _bind(
        snapshot: snapshot,
        path: path,
        key: splitPointer(path).token,
        depth: (rows[parent]?.depth ?? 0) + 1,
        node: descriptor.nodeAt(path),
        stored: resolverMissing,
        effective: resolverMissing,
        storedPresent: false,
        effectivePresent: false,
        hidden: true,
      );
      order.insert(_lastRowOfSubtree(order, parent) + 1, path);
      pending.remove(path);
      progressed = true;
    }
  }

  return _TreeModel(
      Map<String, _NodeBinding>.unmodifiable(rows), List<String>.unmodifiable(order));
}

/// The index just past the last visible row of [path]'s subtree
/// (or the row itself when it has no children in [order]).
int _lastRowOfSubtree(List<String> order, String path) {
  var last = order.indexOf(path);
  if (last < 0) return order.length - 1;
  final prefix = '$path/';
  while (last + 1 < order.length && order[last + 1].startsWith(prefix)) {
    last++;
  }
  return last;
}

class _ChildPosition {
  const _ChildPosition(this.path, this.key, this.stored, this.effective,
      this.storedPresent, this.effectivePresent);

  final String path;
  final String key;
  final Object? stored;
  final Object? effective;
  final bool storedPresent;
  final bool effectivePresent;
}

List<_ChildPosition> _childPositions({
  required String path,
  required DescriptorNode? node,
  required Object? stored,
  required Object? effective,
  required bool storedPresent,
  required bool effectivePresent,
  required CompiledDescriptor descriptor,
  required bool showAbsent,
  required Set<String> redacted,
}) {
  final out = <_ChildPosition>[];
  final type = node?.type;
  if (type == 'array') {
    final list = effectivePresent && effective is List ? effective as List<Object?> : null;
    final storedList = storedPresent && stored is List ? stored as List<Object?> : null;
    final length = (list?.length ?? 0) > (storedList?.length ?? 0)
        ? list!.length
        : storedList?.length ?? 0;
    for (var index = 0; index < length; index++) {
      out.add(_ChildPosition(
        '$path/$index',
        '$index',
        storedList != null && index < storedList.length ? storedList[index] : resolverMissing,
        list != null && index < list.length ? list[index] : resolverMissing,
        storedList != null && index < storedList.length,
        list != null && index < list.length,
      ));
    }
    return out;
  }
  // Object or union container: the merged key set of both views,
  // effective order first, then stored-only keys.
  final map = effectivePresent && effective is Map ? effective as Map<Object?, Object?> : null;
  final storedMap = storedPresent && stored is Map ? stored as Map<Object?, Object?> : null;
  final keys = <String>{
    if (map != null) for (final raw in map.keys) '$raw',
    if (storedMap != null) for (final raw in storedMap.keys) '$raw',
  };
  for (final key in keys) {
    out.add(_ChildPosition(
      '$path/${_escapeToken(key)}',
      key,
      storedMap != null && storedMap.containsKey(key) ? storedMap[key] : resolverMissing,
      map != null && map.containsKey(key) ? map[key] : resolverMissing,
      storedMap?.containsKey(key) ?? false,
      map?.containsKey(key) ?? false,
    ));
  }
  if (showAbsent && node != null) {
    for (final name in _declaredAbsentKeys(node,
        present: keys, path: path, redacted: redacted)) {
      out.add(_ChildPosition(
          '$path/${_escapeToken(name)}', name, resolverMissing, resolverMissing, false, false));
    }
  }
  return out;
}

/// The descriptor-declared keys of [node] that the views do not
/// hold.
///
/// A withheld declared secret is NOT added here — the
/// `secret_redacted` placeholder owns that row, so one pointer never
/// renders twice and a hidden key's NAME never enters the absent
/// list from the descriptor. A declared secret that is merely
/// absent (nothing stored, nothing redacted — e.g. the reader
/// MAY read secrets) gets its ordinary absent row.
List<String> _declaredAbsentKeys(DescriptorNode node,
    {required Set<String> present, required String path, required Set<String> redacted}) {
  final out = <String>[];
  final children = node.children;
  if (children != null) {
    for (final name in children.keys) {
      if (present.contains(name)) continue;
      if (redacted.contains('$path/${_escapeToken(name)}')) continue;
      out.add(name);
    }
  }
  // A closed dynamic-key set (`key_enum`) is enumerable; an
  // open `key_pattern` is not.
  for (final name in node.keyEnum ?? const <String>[]) {
    if (present.contains(name)) continue;
    if (redacted.contains('$path/${_escapeToken(name)}')) continue;
    out.add(name);
  }
  return out;
}

/// Builds one row binding.
_NodeBinding _bind({
  required AisetSnapshot snapshot,
  required String path,
  required String key,
  required int depth,
  required DescriptorNode? node,
  required Object? stored,
  required Object? effective,
  required bool storedPresent,
  required bool effectivePresent,
  required bool hidden,
}) {
  final isContainer =
      node != null && (node.type == 'object' || node.type == 'array' || node.type == 'union');
  // The provenance pass keys the root as '/' and every
  // other position by its pointer; consult both for the root.
  final provenance =
      snapshot.provenance[path] ?? (path.isEmpty ? snapshot.provenance['/'] : null);
  return _NodeBinding(
    path: path,
    key: key,
    depth: depth,
    node: node,
    stored: stored,
    effective: effective,
    inStored: storedPresent,
    inEffective: effectivePresent,
    isContainer: isContainer,
    secretHiddenHere: hidden,
    defaultApplied: provenance?.kind == ProvenanceKind.defaultValue,
    invalidOnDisk: snapshot.issues.any((issue) =>
        issue.path == path &&
        issue.severity == AisetSeverity.error &&
        issue.rule != 'secret_redacted'),
  );
}

String _escapeToken(String token) => token.replaceAll('~', '~0').replaceAll('/', '~1');

/// The array append token of a JSON Pointer
/// (`SPEC.md` amendment 8, `add` at `/list/-`). This mirrors the
/// core's `appendMarker` constant (the same literal the
/// compatibility corpus uses); the core does not re-export that
/// constant from its barrel, and `aiset_core` is
/// not modified, so the widget layer states it here.
const String _appendMarker = '-';

// -- leaf rendering (DAT-01 at display level) ---------------------------

/// The distinct display text for a leaf's state. Absent,
/// explicit null, `false`, `0`, `""` and a materialized default each
/// render differently, and the raw marker object is never shown.
///
/// [valuesAsText] selects the amendment 15 "values-as-text" view:
/// the STORED text (placeholders as their `${VAR}` token, no
/// materialized defaults) instead of the effective value.
String _renderLeafValue(AppLocalizations chrome, _NodeBinding row,
    {required bool valuesAsText}) {
  switch (row.leafState) {
    case _LeafState.secretHidden:
      // `SPEC_.md` amendment 44's minimal read gate: masked +
      // label + reason, NEVER a value or a value-shape hint.
      return '${chrome.hiddenSecretMask} '
          '(${chrome.indicatorSecret}: '
          '${chrome.reasonSecretHidden})';
    case _LeafState.container:
      return row.node?.type == 'array'
          ? chrome.shapeArray
          : chrome.shapeObject;
    case _LeafState.absent:
      return chrome.leafAbsent;
    case _LeafState.explicitNull:
      return chrome.leafExplicitNull;
    case _LeafState.falseValue:
      return chrome.leafFalse;
    case _LeafState.zero:
      return chrome.leafZero;
    case _LeafState.emptyString:
      return chrome.leafEmptyString;
    case _LeafState.template:
      final Object? ref =
          row.stored is TemplateRef ? row.stored : row.effective;
      return (ref! as TemplateRef).sourceText;
    case _LeafState.defaulted:
      return '${_plainValueText(chrome, row.effective)} '
          '(${chrome.indicatorDefaultApplied})';
    case _LeafState.storedValue:
      if (valuesAsText && row.inStored && !isMissing(row.stored)) {
        return _plainValueText(chrome, row.stored);
      }
      return _plainValueText(
          chrome, isMissing(row.effective) ? row.stored : row.effective);
  }
}

/// The literal text of a scalar value: quoted strings
/// (so `""` differs from absence), bare numbers/bools
/// (`true`/`false` keep their JSON spelling), explicit `null`
/// rendered as the amendment-2 chrome text.
String _plainValueText(AppLocalizations chrome, Object? value) {
  if (isMissing(value)) return chrome.leafAbsent;
  return switch (value) {
    null => chrome.leafExplicitNull,
    final TemplateRef ref => ref.sourceText,
    final String text => '"$text"',
    final bool flag => flag ? chrome.leafTrue : chrome.leafFalse,
    _ => '$value',
  };
}

// -- inline editor value text <-> JSON5 submission ------------------

/// The initial buffer of the inline editor: a staged `set`'s
/// draft text (the row's own pending value, so
/// re-tapping a staged row fixes the draft in place), else the
/// leaf's stored/effective text.
String _initialBuffer(_NodeBinding row, AisetOperation? staged) {
  final draft = staged?.valueText;
  if (draft == null) return _scalarToText(row);
  return switch (row.node?.type ?? 'any') {
    'string' => _unquoteJson(draft),
    _ => draft,
  };
}

/// The plain text of a JSON5-quoted string submission;
/// unparseable or unquoted text is returned as-is (it is the
/// user's own draft buffer, not a document value).
String _unquoteJson(String text) {
  final trimmed = text.trim();
  final quoted = trimmed.length >= 2 &&
      ((trimmed.startsWith('"') && trimmed.endsWith('"')) ||
          (trimmed.startsWith("'") && trimmed.endsWith("'")));
  if (!quoted) return text;
  try {
    final decoded = jsonDecode(trimmed);
    return decoded is String ? decoded : text;
  } on FormatException {
    return text;
  }
}

/// The initial buffer of the inline scalar editor: the STORED
/// text (a template row keeps editing its `${VAR}` token, never a
/// resolved value — amendment 15's template/resolved field split),
/// or the effective value text for a defaulted leaf.
String _scalarToText(_NodeBinding row) {
  if (row.inStored && !isMissing(row.stored)) return _plainScalarText(row.stored);
  if (!isMissing(row.effective)) return _plainScalarText(row.effective);
  return '';
}

String _plainScalarText(Object? value) {
  if (value is TemplateRef) return value.sourceText;
  if (value is String) return value;
  if (value == null) return 'null';
  return '$value';
}

/// The JSON5 [AisetOperation.valueText] submitted for a
/// plain-text scalar input of node type [type].
///
/// The typed rule: string nodes submit a JSON5-quoted string
/// ([jsonEncode] output is valid JSON5, and a quoted `"${VAR}"`
/// re-parses as a placeholder, so the template path stays open);
/// int/number/bool nodes submit their bare literal. `null` answers
/// an empty buffer — incomplete local input stays the editing
/// buffer and commits NOTHING (`SPEC.md` amendment 17); the service
/// re-validates every submission (HUI-09).
String? _scalarSubmission(String type, String text) {
  final trimmed = text.trim();
  switch (type) {
    case 'string':
      return jsonEncode(text);
    case 'int':
      return RegExp(r'^-?\d+$').hasMatch(trimmed) ? trimmed : null;
    case 'number':
      return trimmed.isNotEmpty && double.tryParse(trimmed) != null
          ? trimmed
          : null;
    case 'bool':
      return (trimmed == 'true' || trimmed == 'false') ? trimmed : null;
    default:
      return trimmed.isEmpty ? null : trimmed;
  }
}

// -- draft/validation readings -----------------------------------

/// The staged `set` operations of the draft, keyed by the pointer
/// they address; drives the "pending" badge. (A path staged twice
/// keeps the LAST badge value — the batch applies sequentially, the
/// service's own semantics.)
Map<String, AisetOperation> _stagedSets(List<AisetOperation> staged) => {
      for (final op in staged)
        if (op.kind == AisetOperationKind.set) op.path: op,
    };

/// The row pointer a staged operation shows up on: an append
/// addresses the CONTAINER row (`/list/-` badges `/list`), a
/// `move` badges its SOURCE item, every other operation
/// badges its own path — which for a key not yet created simply
/// matches no visible row, and the badge is then inert.
String _draftBadgePath(AisetOperation op) {
  if (op.kind == AisetOperationKind.move) return op.from ?? op.path;
  if (op.kind == AisetOperationKind.add && op.path.endsWith('/$_appendMarker')) {
    return parentPointerText(op.path);
  }
  return op.path;
}

/// The pointers of [staged] carrying ANY operation kind —
/// the draft badge (slice 3c: the badge no longer means `set`
/// alone).
Set<String> _stagedTargets(List<AisetOperation> staged) =>
    {for (final op in staged) _draftBadgePath(op)};

/// The chrome label of an operation kind (the draft
/// panel and the row badge; the wire vocabulary itself is the
/// core's `AisetOperationKind.label`).
String _operationKindLabel(AppLocalizations chrome, AisetOperationKind kind) =>
    switch (kind) {
      AisetOperationKind.set => chrome.opSet,
      AisetOperationKind.add => chrome.opAdd,
      AisetOperationKind.remove => chrome.opRemove,
      AisetOperationKind.move => chrome.opMove,
      AisetOperationKind.rename => chrome.opRename,
      AisetOperationKind.drop => chrome.opDrop,
    };

/// One draft-panel row: `kind path = draft text` /
/// `kind from → to`, mirroring the operation envelope's own
/// arguments. The draft text is the USER's staged
/// submission, never a value read from storage — except that a
/// submission addressing a position the snapshot flags secret
/// (hidden or masked) renders [AppLocalizations.hiddenSecretMask]
/// in place of the value text: `SPEC_.md` amendment 44's rule that
/// masking applies to EVERY display surface of a secret value
/// covers the draft panel too, and a stale staged secret must not
/// sit there in plain text (`SPEC.md` amendment 18's coherence
/// is kept — the row still names the operation).
String _describeOperation(AppLocalizations chrome, AisetOperation op,
    {required bool maskValue}) {
  final kind = _operationKindLabel(chrome, op.kind);
  final value = maskValue ? chrome.hiddenSecretMask : (op.valueText ?? '');
  return switch (op.kind) {
    AisetOperationKind.set || AisetOperationKind.add => '$kind ${op.path} = $value',
    AisetOperationKind.move => '$kind ${op.from ?? ''} → ${op.path}',
    AisetOperationKind.rename => '$kind ${op.path} → ${op.to ?? ''}',
    AisetOperationKind.remove || AisetOperationKind.drop => '$kind ${op.path}',
  };
}

/// Whether [path] or any ANCESTOR container of it is a hidden or
/// masked-secret row of [model]. The walk is textual (via
/// [parentPointerText]) so escaped tokens survive, and it stops at
/// the root. A staged value beneath a secret subtree is itself a
/// secret value, so the whole chain is checked,
/// not only the position.
bool _secretMaskWalk(_TreeModel model, String path) {
  var cursor = path;
  while (cursor.isNotEmpty) {
    final row = model[cursor];
    if (row != null && (row.secretHiddenHere || row.maskedSecret)) return true;
    final parent = parentPointerText(cursor);
    if (parent == cursor) break;
    cursor = parent;
  }
  return false;
}

/// The value-text masking decision of one draft row: the
/// operation's own position or its container is a secret
/// surface (`SPEC_.md` amendment 44: masking applies to every
/// display surface of a secret value, the draft panel included).
bool _secretMaskOperation(_TreeModel model, AisetOperation op) =>
    _secretMaskWalk(model, op.path) || _secretMaskWalk(model, parentPointerText(op.path));

/// The CURRENT validation's blocking issues by path —
/// the per-row error chips. `null` validation, a stale one,
/// and a valid batch all answer empty (the controller stamps its
/// own currency, amendment 17's stale-result rule).
Map<String, List<AisetIssue>> _currentErrorPaths(AisetEditorController controller) {
  final validation = controller.lastValidation;
  if (validation == null || !controller.validationIsCurrent(validation) || validation.valid) {
    return const {};
  }
  final out = <String, List<AisetIssue>>{};
  for (final issue in validation.issues) {
    if (issue.severity != AisetSeverity.error) continue;
    out.putIfAbsent(issue.path, () => <AisetIssue>[]).add(issue);
  }
  return out;
}
