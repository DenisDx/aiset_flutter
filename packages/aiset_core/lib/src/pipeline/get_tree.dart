part of 'pipeline.dart';

/// The subtree snapshot for an editor or a remote tree client:
/// `AisetService.getTree` and the value types it answers with
/// (`SPEC.md` amendment 14's mandatory `getTree`; the
/// `proposal_stage4_service_operations.md` §4e design A1/A2, slice V1;
/// acceptance UI-02 + SEC-01, proposed overlay ID TREE-01).
///
/// One walk joins, per position, the stored source text (`source` view)
/// or the resolved value (`effective` view), the descriptor's field
/// metadata ([AisetTreeNode.field]) and the per-node capability map
/// ([AisetNodeCapabilities]). It is built from the SAME state machinery
/// [AisetService.load] uses - the cached state or one `_reload` - so no
/// second snapshot path exists. Each view's text answers only in its own
/// view: the serializer structurally never populates `effectiveText`
/// for a source snapshot or `valueText` for an effective one, and
/// [AisetTreeNode.toMap] emits only the selected member (design A1:
/// the executed source entry carries no `effective`
/// key).
///
/// The secret rule is the baseline's own comment (`tree.py:147-148`,
/// "A fragment containing an inaccessible secret is denied, not
/// redacted") applied PER FRAGMENT, because a whole-tree snapshot that
/// denied the document would make the non-secret rows unrenderable
/// (design A1/A2). The question is asked by the ONE shared
/// `AisetService._governingNode` resolution that `_authorized` and `get`
/// ask - injected into the walk as a closure exactly like
/// `exportDocument` injects the same seam - so a position cannot be secret
/// to this surface and open to another (SEC-01), and this file adds no
/// parallel secrecy or redaction path. DENIED is not HIDDEN: a denied
/// fragment keeps its pointer, shape and declared child structure; what it
/// never carries is a value, a source text, a comment, an origin or a
/// secret-VALUE-BEARING field member, and its capabilities are all
/// false.
///
/// The corrected part (amendment 38; design A2's non-optional F1 rule):
/// the executed baseline nulls the value while still shipping the secret's
/// declared `default` and `description` on the `access_denied` node. On a
/// DENIED fragment this surface therefore keeps ONLY the structural
/// field keys - `type`, `secret`, `apply` - and removes `default`, `enum`,
/// `const`, `description` and `title` (with any localized-text objects
/// inside them). Honest boundary (design A2): the stripped members are
/// descriptor declarations and the descriptor is not itself secret - a
/// `descriptorRaw` principal reads the same declarations through
/// [AisetService.descriptorSourceOf]. The strip is contract consistency (a
/// fragment reporting `accessDenied: true` must not simultaneously report
/// what the value at that position would be) and it is denial-scoped: an
/// open fragment keeps its full metadata.
///
/// V1 boundaries (the design's A6 splits the capability matrix and the
/// corpus into V2/V3; reported to the coordinator):
///
/// * The V1 brief returns the fragment's root [AisetTreeNode] and defines
///   no envelope type; the design's 9-key `service.tree` envelope
///   (revision tokens, `loaded_from`, `invalid_on_disk`) is a V2/V3
///   surface question, with [AisetService.revisionPair] answering
///   the revision-consistency need meanwhile.
/// * [AisetTreeNode.origin] is the V1 shape `{kind, variable?, layer?}`;
///   the baseline's extra `variables`/`source` provenance members are not
///   carried, and a denied fragment reports no origin at all.
/// * [AisetTreeNode.field] is built from the COMPILED descriptor node, so
///   it carries the resolved `default`/`const`/`enum` and the INHERITED
///   `secret`/`read_only`/`apply` flags; a localized `description`/`title`
///   is projected as its locale-unaware resolved text, never as the raw
///   wrapper object. No `locale` parameter exists in V1.
/// * A CONTAINER position's [AisetTreeNode.valueText] and
///   [AisetTreeNode.effectiveText] answer null in BOTH views: a
///   container's value is represented by its ordered
///   [AisetTreeNode.children]/[AisetTreeNode.items], never duplicated as one
///   subtree value or one whole-subtree source slice - which is also what
///   keeps an open object's row from ever shipping a nested secret child's
///   bytes.
/// * A principal whose authorization projection withheld anything
///   (`rawSourceVisible == false`) gets `null` source texts and no comments
///   on every fragment, denied or not - the exact rule `get`
///   documents for `AisetValueResult.sourceText`.
/// * A denied object lists its DECLARED children (each denied in turn) and
///   no stored keys; a denied array lists no items. That is the
///   conservative V1 reading of "denied is not hidden"; V2/V3 pin the
///   executed baseline shape. For the same structural reason [AisetTreeNode.exists]
///   answers from the state's own stored tree, so a denied
///   fragment can report `exists: true` (a value is
///   stored there) while its text and origin are
///   withheld.
/// * Each entry carries the snapshot's [AisetTreeNode.view] so [AisetTreeNode.toMap]
///   can emit the baseline's always-present single view key (`value_text` or
///   `effective`) even when its text is null.
/// * [AisetTreeNode.matchedOption] is populated for a declared `union` whose
///   stored value validates against one of its alternatives (slice V2c,
///   finding F-V2B-6); [AisetTreeNode.template] and
///   [AisetTreeNode.additionalChild] are contract fields still left
///   unpopulated (TODO(s4e-V3)), and the conditional `unsupported`
///   capability is populated only with the executed `"hooks"` reason.

/// Which value view one [AisetService.getTree] snapshot answers with
/// (design A1; the V1 brief's name for the mode enum). An unknown
/// mode cannot reach the Dart service - the call takes the enum; a remote
/// route's string is refused `BAD_REQUEST` by the caller that parses it.
enum AisetTreeView {
  /// The stored source: each stored leaf carries its exact source text
  /// ([AisetTreeNode.valueText]).
  source('source'),

  /// The resolved value: each leaf carries its effective value rendered
  /// as text ([AisetTreeNode.effectiveText]).
  effective('effective');

  const AisetTreeView(this.label);

  /// The wire spelling.
  final String label;

  /// The view named by [label], or `null` for an unknown name.
  static AisetTreeView? tryParse(String label) {
    for (final view in AisetTreeView.values) {
      if (view.label == label) return view;
    }
    return null;
  }

  @override
  String toString() => 'AisetTreeView($label)';
}

/// The shape of one [AisetTreeNode]'s position - the baseline `_kind_of`
/// vocabulary (`tree.py:435`); the design executed all six spellings.
enum AisetTreeKind {
  /// A scalar leaf.
  leaf('leaf'),

  /// An object container.
  objectNode('object'),

  /// An array container.
  array('array'),

  /// One item of an array; the executed baseline reports `remove` and
  /// `reorder` on the ITEM.
  arrayItem('array_item'),

  /// A dynamically-governed position: the CONTAINER whose keys
  /// `additional_children` governs (when it declares no children of its
  /// own), and an OBJECT entry under such a container. A SCALAR entry
  /// under one is `leaf`, exactly as the baseline's `_kind_of`
  /// partitions it (the V2c fix F-V2B-4).
  dynamicKey('dynamic_key'),

  /// The position has no descriptor governance at all.
  undeclared('undeclared');

  const AisetTreeKind(this.label);

  /// The wire spelling.
  final String label;

  /// The kind named by [label], or `null` for an unknown name.
  static AisetTreeKind? tryParse(String label) {
    for (final kind in AisetTreeKind.values) {
      if (kind.label == label) return kind;
    }
    return null;
  }

  @override
  String toString() => 'AisetTreeKind($label)';
}

/// The per-node edit affordances of one [AisetTreeNode] - the
/// contract the amendment-15 generated editor drives its controls from
/// (UI-02).
///
/// The six always-present keys and their fixed order are the executed
/// baseline's (`tree.py:41 Capabilities.to_dict`): `edit, add, remove,
/// reorder, add_child, remove_child`, then the conditional `key_options`,
/// `key_pattern` and `unsupported`, which [toMap] emits ONLY when
/// non-empty/non-null, exactly like the baseline.
///
/// The decisions are THIS core's own write/affordance rules:
/// `edit`/`add`/`reorder` are the conjunctions `authorization.dart` applies
/// in `_authorizeWrite`, `_authorizeAdd` and `_authorizeMove`, and the two
/// container affordances and this row's own `remove` ASK the write path's
/// removal/creation seams (`_governedNode` + `_authorizeRemoval`,
/// `_authorizeAdd` and the `_authorizeCreatedValueAt` it reaches)
/// whether the matching staged operation would be
/// accepted. Nothing here is a second truth table, so a
/// capability can neither promise an operation `applyOperations`
/// refuses nor withhold one it accepts (the V2c fixes F-V2B-1/2/3a/3b/6b).
/// Where the executed baseline matrix disagrees with our write path the
/// write path wins: the array-container `remove` row (the baseline's tree
/// skips the fixed-declared-child rule for arrays), the closed-object
/// `remove_child` row, and the `union` `add_child` row (`_authorizeAdd`
/// refuses a key under a union, which the baseline's own tree
/// promises). The design's ESCALATE-1 - which surface the UI consults once
/// this map exists - stays open for 4e-ui.
final class AisetNodeCapabilities {
  /// Creates one node's capability map; [keyOptions] is stored
  /// unmodifiable.
  AisetNodeCapabilities({
    required this.edit,
    required this.add,
    required this.remove,
    required this.reorder,
    required this.addChild,
    required this.removeChild,
    List<String>? keyOptions,
    this.keyPattern,
    this.unsupported,
  }) : keyOptions = keyOptions == null ? null : List<String>.unmodifiable(keyOptions);

  /// Every capability false, nothing conditional: the answer of a DENIED
  /// fragment (SEC-01; the executed `/credentials` no-secret-reader row).
  const AisetNodeCapabilities.none()
      : edit = false,
        add = false,
        remove = false,
        reorder = false,
        addChild = false,
        removeChild = false,
        keyOptions = null,
        keyPattern = null,
        unsupported = null;

  /// Whether the value at this position may be rewritten. The root pointer
  /// answers false: a whole-document replacement is the separate `replace`
  /// operation, not an edit of this row.
  final bool edit;

  /// Whether an item may be appended to this array container: the array is
  /// present in the source, is not `read_only`/`const`, is writable
  /// for this principal and declares an item shape - the four answers of
  /// `_authorizeAdd`'s append branch.
  final bool add;

  /// Whether this position may be removed from its container: the answer of
  /// the write path's own removal rule for that key
  /// (`authorization.dart`'s `_governedNode` + `_authorizeRemoval`, asked by
  /// [_TreeWalk._removalAccepted]), plus the presence the
  /// `remove` operation requires. An array item passes it because the
  /// fixed-declared-child refusal addresses an OBJECT parent (an item's own
  /// `read_only`/`const` flags do not block removing it); a declared child of
  /// an object with no dynamic children is a fixed member and answers
  /// false; an undeclared stored key answers through the separate
  /// `drop` vocabulary.
  final bool remove;

  /// Whether this array item may be reordered: only items of a writable,
  /// non-`read_only`, non-`const` array move, and the secret question is the
  /// ITEM's own - the three refusals `_authorizeMove` makes.
  final bool reorder;

  /// Whether a new key may be created under this object container: the
  /// container governs a dynamic key that may still be added, or it
  /// declares a child the document does not have yet and whose value
  /// the write path would accept. A closed object whose declared children
  /// are all stored answers false - `add` of a stored key is refused as a
  /// duplicate and a new key is refused as not permitted.
  final bool addChild;

  /// Whether a key may be removed from this object container: one of the keys the
  /// container GOVERNS and the document HAS passes the write path's removal rule.
  /// A declared child of a CLOSED object never does - it is a fixed member - so
  /// a closed object answers false even though its own `edit` is true. This is the
  /// container's KEY-LEVEL question, never its own removability: the pinned
  /// `/box/levels` row reports `remove_child: true` while the same node's
  /// `remove` is false (`test/functional/get_tree_test.dart`, test 10, with
  /// test 18 attesting that `remove /box/levels/http` is accepted).
  final bool removeChild;

  /// The closed set of keys this object governs (`key_enum`):
  /// emitted ONLY when non-empty, as the baseline's `key_options`.
  final List<String>? keyOptions;

  /// The pattern a new dynamic key must match (`key_pattern`): emitted ONLY
  /// when non-null, like the baseline.
  final String? keyPattern;

  /// Why this subtree reports no edit capabilities at all, in the
  /// baseline's wire spelling (V1 populates the executed `"hooks"`
  /// reason only, see the file header); emitted ONLY when non-null.
  final String? unsupported;

  /// The wire projection: the six always-present keys in the baseline's
  /// order, then the conditional keys only when they carry something.
  Map<String, Object?> toMap() => {
        'edit': edit,
        'add': add,
        'remove': remove,
        'reorder': reorder,
        'add_child': addChild,
        'remove_child': removeChild,
        if (keyOptions != null && keyOptions!.isNotEmpty) 'key_options': keyOptions,
        if (keyPattern != null) 'key_pattern': keyPattern,
        if (unsupported != null) 'unsupported': unsupported,
      };

  @override
  String toString() => 'AisetNodeCapabilities(${toMap()})';
}

/// Where one position's value came from: the small immutable projection of
/// the snapshot's [Provenance] (design V1: `{kind, variable?, layer?}`).
/// It names sources, never values (`SPEC.md` amendment 6).
final class AisetTreeOrigin {
  /// Creates one origin entry.
  const AisetTreeOrigin({required this.kind, this.variable, this.layer});

  /// The provenance kind's wire label - `file`, `environment`, `default` or
  /// `layer` - or `absent` when the position holds no value. The baseline's
  /// tree reports `{kind:'default'}` for an absent-with-default node and
  /// `{kind:'absent'}` for a position with nothing (design A2's executed
  /// answer), and this surface matches; `file` versus `default` follows the
  /// same provenance rules as [AisetService.get]
  /// (`SPEC_.md` 38, report A27).
  final String kind;

  /// The variable that supplied the value, for an `environment` origin.
  final String? variable;

  /// The owning layer, for a `layer` origin.
  final String? layer;

  /// The wire projection; the conditional members appear only when set.
  Map<String, Object?> toMap() => {
        'kind': kind,
        if (variable != null) 'variable': variable,
        if (layer != null) 'layer': layer,
      };

  @override
  bool operator ==(Object other) =>
      other is AisetTreeOrigin &&
      other.kind == kind &&
      other.variable == variable &&
      other.layer == layer;

  @override
  int get hashCode => Object.hash(kind, variable, layer);

  @override
  String toString() => 'AisetTreeOrigin($kind'
      '${variable == null ? '' : ', var $variable'}'
      '${layer == null ? '' : ', layer $layer'})';
}

/// One entry of an [AisetService.getTree] snapshot: the value at a pointer
/// together with its structure, descriptor metadata and capabilities;
/// immutable and recursive (design A1's entry shape, named
/// [AisetTreeNode] per the V1 brief).
///
/// Absent-versus-null keeps the repository's established vocabulary
/// (`SPEC.md` amendment 2, `views.dart`): an absent position answers a
/// `null` view text with `exists: false`, and a not-applicable shape member
/// is a `null` [children]/[items]/[field]/[origin]. In the effective view an
/// explicit JSON `null` is the text `'null'` - distinct from the absent
/// position's `null` field. A denied fragment answers both view texts null
/// with `accessDenied: true`.
///
/// [toString] never echoes a value or a source text; it names the pointer
/// and the shape (`SPEC.md` amendments 26 and 36).
final class AisetTreeNode {
  /// Creates one entry; [comments], [children] and [items] are stored
  /// unmodifiable.
  AisetTreeNode({
    required this.path,
    required this.view,
    required this.exists,
    required this.accessDenied,
    required this.kind,
    required this.type,
    required this.apply,
    required this.valueText,
    required this.effectiveText,
    required this.origin,
    required this.capabilities,
    required this.field,
    List<String>? comments,
    List<AisetTreeNode>? children,
    List<AisetTreeNode>? items,
    this.matchedOption,
    this.template,
    this.additionalChild,
  })  : comments = comments == null ? null : List<String>.unmodifiable(comments),
        children = children == null ? null : List<AisetTreeNode>.unmodifiable(children),
        items = items == null ? null : List<AisetTreeNode>.unmodifiable(items);

  /// The pointer this entry answers, in the baseline's textual spelling (the
  /// root is the empty string).
  final String path;

  /// The view this fragment was built for. It selects which single value
  /// key [toMap] emits (`value_text` versus `effective`) with the baseline's
  /// always-present emission - a source entry carries no `effective`
  /// key even when its text is null (design A1's executed key list).
  final AisetTreeView view;

  /// Whether the DOCUMENT holds a value at this pointer, as opposed to a
  /// position only the descriptor declares
  /// (`SPEC.md` amendment 2: absent and null are distinct).
  final bool exists;

  /// Whether this fragment is DENIED to the caller: the position is governed
  /// by a secret the principal may not read (SEC-01 per-fragment DENIAL,
  /// `tree.py:147-148`). DENIED is not HIDDEN - the pointer, the shape, the
  /// declared child structure and the structural field keys stay visible -
  /// but no value, source text, comment, origin or secret-value-bearing
  /// field metadata travels with it, and its capabilities are all
  /// false.
  final bool accessDenied;

  /// The value shape of this position.
  final AisetTreeKind kind;

  /// The declared type of the governing node, or `'undeclared'`.
  final String type;

  /// The governing node's apply policy (`live`/`reload`/`restart`), or `null`
  /// for an undeclared position - which means `restart` per `SPEC.md`
  /// amendment 8 without pretending it was declared.
  final String? apply;

  /// The exact source text of a stored LEAF, source view only; `null` in the
  /// effective view, at a container position (the value is the ordered
  /// [children]/[items]), when absent, when denied, or when the raw
  /// source is withheld from this principal (the `get` rule).
  final String? valueText;

  /// The effective value of a leaf rendered as text, effective view only;
  /// `null` in the source view, at a container position (the value is the
  /// ordered [children]/[items]), when absent, and when denied. An explicit
  /// JSON null is the text `'null'`, distinct from this field's `null`.
  final String? effectiveText;

  /// Where the value came from; `null` for a denied fragment (the DENIAL rule
  /// reveals not even a variable name) and for a position with nothing to
  /// attribute.
  final AisetTreeOrigin? origin;

  /// The edit affordances of this position; [AisetNodeCapabilities.none] on a
  /// denied fragment.
  final AisetNodeCapabilities capabilities;

  /// The descriptor's field metadata for this position, pointer-addressed,
  /// or `null` where nothing governs it.
  ///
  /// On a DENIED fragment this map holds ONLY the structural keys - `type`,
  /// `secret`, `apply` - with `default`, `enum`, `const`, `description` and
  /// `title` stripped (the corrected secret rule, design A2/F1).
  final Map<String, Object?>? field;

  /// The verbatim text of the comments this entry OWNS (CST ownership), or
  /// `null` when it owns none - the baseline emits `comments` only when
  /// non-empty. Comments are user-written document data, so a denied fragment
  /// reports none, exactly as it reports no value.
  final List<String>? comments;

  /// The object's children: the stored keys in FILE order, then the
  /// declared-but-absent children in DECLARATION order at the end (executed
  /// baseline order: `{ middle: 2, zebra: 1 }` stored against the declaration
  /// `zebra, alpha, middle` answers `['/middle', '/zebra', '/alpha']`
  /// with `/alpha` absent). `null` when this position is not an object.
  final List<AisetTreeNode>? children;

  /// The array's items in file order; `null` when this position is not an
  /// array.
  final List<AisetTreeNode>? items;

  /// The index of the alternative a declared `union` VALUE matched.
  ///
  /// A `union` reports the index of the FIRST alternative its
  /// STORED value validates against (slice V2c, finding F-V2B-6: the
  /// baseline resolves the active alternative the same way,
  /// `tree.py:154-159` + `tree.py:425 _matched_option`), and that
  /// alternative owns the row's declared child tail, its candidate key names
  /// and its `key_options`/`key_pattern`. It is
  /// `null` - and [toMap] emits no `matched_option` - when the union has
  /// no alternatives, when its position is absent, when no
  /// alternative accepts the stored value, and on a DENIED fragment (which
  /// reveals no fact about the withheld value, SEC-01). `template` and
  /// [additionalChild] stay unpopulated TODO(s4e-V3) fields.
  final int? matchedOption;

  /// The unresolved `${VAR}` placeholder this stored leaf
  /// holds.
  ///
  /// TODO(s4e-V3): not populated - see the file header.
  final TemplateRef? template;

  /// The metadata projection of the `additional_children` node
  /// governing this object container.
  ///
  /// TODO(s4e-V3): not populated - see the file header.
  final Map<String, Object?>? additionalChild;

  /// The wire projection, baseline-keyed. The always-present members are the
  /// executed node list (`path, exists, access_denied, origin, kind,
  /// capabilities, field, apply, type, children, items`) plus the ONE view
  /// member the snapshot was taken for (`value_text` in the source
  /// view, `effective` in the effective view, selected by [view] and emitted
  /// with the baseline's always-present rule even when its text is
  /// null; the serializer never populates the other). `comments` and the three
  /// optional members appear only when they carry something, like the
  /// baseline. Key ORDER follows the
  /// executed entry and is not itself the contract (the corpus compares
  /// `field` maps with sorted keys); the ORDER of [children]/[items] IS.
  Map<String, Object?> toMap() => <String, Object?>{
        'path': path,
        'exists': exists,
        'access_denied': accessDenied,
        'origin': origin?.toMap(),
        'kind': kind.label,
        'capabilities': capabilities.toMap(),
        if (view == AisetTreeView.source || valueText != null) 'value_text': valueText,
        if (view == AisetTreeView.effective || effectiveText != null)
          'effective': effectiveText,
        'field': field,
        'apply': apply,
        'type': type,
        if (comments != null && comments!.isNotEmpty) 'comments': comments,
        if (matchedOption != null) 'matched_option': matchedOption,
        if (template != null) 'template': template!.sourceText,
        if (additionalChild != null) 'additional_child': additionalChild,
        'children': children == null ? null : [for (final c in children!) c.toMap()],
        'items': items == null ? null : [for (final i in items!) i.toMap()],
      };

  @override
  String toString() => 'AisetTreeNode($path, ${kind.label}'
      '${accessDenied ? ', DENIED' : ''}'
      '${exists ? '' : ', absent'})';
}

// -- the serializer ----------------------------------------------------------

/// Builds the [AisetTreeNode] fragment of [path] from one service state.
///
/// Library-internal (not in the barrel): only
/// [AisetService.getTree] calls it, and it passes the service's ONE
/// `_governingNode` resolution as [governingNode] - exactly how
/// `exportDocument` injects the same seam into `_exportOmittedSource` - so
/// the secret question has one answer across every SEC-01 surface.
/// [snapshot] is the service's cached-or-reloaded state (the same
/// object [AisetService.load] hands out, so no second snapshot path
/// exists); [authorized] is the caller's projection through the one
/// `_authorized` filter, consulted for the two things a
/// per-fragment walk cannot decide for itself: whether any raw
/// source byte is visible to this caller at all, and the
/// already-projected provenance map behind [AisetTreeNode.origin].
///
/// Walking the UNPROJECTED state is what makes the DENIAL shape work:
/// `_authorized` DROPS a secret subtree, and a dropped subtree would make
/// the baseline's "denied is not hidden" (the pointer, shape and declared
/// child structure stay visible) impossible to report.
/// Safety does not depend on the trees: the DENIAL predicate is the same
/// `_governingNode` secret answer `_authorized` drops the same pointer on
/// (the compiler inherits `secret` into every descendant, so each position
/// of a secret subtree denies individually), a denied fragment
/// never has its value, text, comment or origin read, and a
/// container position emits no whole-subtree value or slice.
AisetTreeNode _buildTreeFragment({
  required CompiledDescriptor descriptor,
  required AisetSnapshot snapshot,
  required AisetSnapshot authorized,
  required Principal principal,
  required String path,
  required AisetTreeView view,
  required DescriptorNode? Function(String pointer) governingNode,
}) =>
    _TreeWalk(
      descriptor: descriptor,
      snapshot: snapshot,
      authorized: authorized,
      principal: principal,
      view: view,
      governingNode: governingNode,
    ).entry(path);

/// The joined per-position walk of one snapshot. It holds no state
/// of its own and writes nothing.
final class _TreeWalk {
  const _TreeWalk({
    required this.descriptor,
    required this.snapshot,
    required this.authorized,
    required this.principal,
    required this.view,
    required this.governingNode,
  });

  final CompiledDescriptor descriptor;

  /// The service's cached-or-reloaded state; its trees are walked for
  /// structure (`exists`, the child sequences) and its raw CST
  /// answers the source slices while [AisetSnapshot.rawSourceVisible]
  /// permits. See `_buildTreeFragment` for why the walk runs over
  /// the unprojected state and stays safe.
  final AisetSnapshot snapshot;

  /// The caller's authorization projection through the one `_authorized`
  /// filter: its rawSourceVisible gates every source text and
  /// comment, and its provenance map is the origin source.
  final AisetSnapshot authorized;

  final Principal principal;
  final AisetTreeView view;

  /// The ONE secret question: the service's `_governingNode` resolution
  /// (`nodeAt(pointer) ?? nodeAt(parent)`) - injected so this serializer
  /// adds no parallel check.
  final DescriptorNode? Function(String pointer) governingNode;

  Object? get _stored => snapshot.storedTree;
  Object? get _effective => snapshot.effectiveTree;

  /// Builds [pointer]'s entry and recurses into its children/items.
  AisetTreeNode entry(String pointer) {
    // The DENIAL asks the shared `_governingNode` answer - the same
    // resolution `_authorized` and `get` ask (SEC-01). SHAPE comes from the
    // strict declaration: an undeclared position is reported but
    // never descended into (it has no governance to walk).
    final denied =
        !principal.has(AisetPermission.readSecret) && (governingNode(pointer)?.secret ?? false);
    final declared = descriptor.nodeAt(pointer);
    final isObject = declared != null && (declared.type == 'object' || declared.type == 'union');
    final isArray = declared != null && declared.type == 'array';
    // The active alternative of a union position (finding F-V2B-6):
    // it answers `matchedOption`, supplies the declared-absent child tail
    // and owns the container affordances. A DENIED fragment resolves none:
    // which alternative the withheld VALUE fits is itself a fact about that
    // value, and the denial withholds value facts (SEC-01).
    final match = denied ? null : _matchedAlternative(pointer, declared);
    return AisetTreeNode(
      path: pointer,
      view: view,
      exists: !isMissing(lookupStored(_stored, pointer)),
      accessDenied: denied,
      kind: _kindOf(pointer, declared),
      type: declared?.type ?? 'undeclared',
      apply: declared?.apply,
      valueText:
          denied || view != AisetTreeView.source || isObject || isArray
              ? null
              : _sourceTextAt(pointer),
      effectiveText: denied || view != AisetTreeView.effective || isObject || isArray
          ? null
          : _effectiveTextAt(pointer),
      origin: denied ? null : _originOf(pointer),
      capabilities: denied
          ? const AisetNodeCapabilities.none()
          : _capabilitiesFor(pointer, declared, alternative: match?.node),
      field: _fieldFor(declared, denied),
      comments: denied ? null : _commentsAt(pointer),
      matchedOption: match?.index,
      children: isObject ? _childrenOf(pointer, declared, denied, alternative: match?.node) : null,
      items: isArray ? _itemsOf(pointer, denied) : null,
    );
  }

  /// The first `children_options` alternative the STORED value of a union
  /// position validates against - the baseline's active-alternative
  /// resolution (`tree.py:154-159` and `_matched_option`,
  /// `tree.py:425`), which asks the ONE validator the write pipeline's
  /// validate stage asks rather than a second match rule.
  ///
  /// `null` - no matched alternative, no `matchedOption` - when the
  /// position declares no union, when it has no stored value, and when no
  /// alternative accepts the value. The validation runs with
  /// [Limits.defaultProfile]: the capability row is an affordance
  /// hint, and the service's answer at apply time stays authoritative
  /// (HUI-09), exactly as for the rest of the map.
  ({int index, DescriptorNode node})? _matchedAlternative(
      String pointer, DescriptorNode? declared) {
    if (declared == null || declared.type != 'union') return null;
    final options = declared.optionNodes;
    if (options == null || options.isEmpty) return null;
    final stored = lookupStored(_stored, pointer);
    if (isMissing(stored)) return null;
    for (var index = 0; index < options.length; index++) {
      if (validateValue(stored, options[index], pointer).isEmpty) {
        return (index: index, node: options[index]);
      }
    }
    return null;
  }

  // -- value, origin, kind ---------------------------------------------------

  /// The exact source slice of a stored leaf, or `null` when the position is
  /// absent or the raw source is withheld from this caller - the same
  /// gate and the same answer `get` gives
  /// `AisetValueResult.sourceText` ("a non-secret path under a document that
  /// declares a secret elsewhere still reports its values, and its source
  /// text is simply not available to this principal").
  String? _sourceTextAt(String pointer) {
    if (isMissing(lookupStored(_stored, pointer))) return null;
    if (!authorized.rawSourceVisible) return null;
    return sourceSliceAt(snapshot.document, pointer);
  }

  /// The effective value of a leaf rendered as text: the most direct
  /// reading of the resolved value (`80`, `amy`, `true`, and the
  /// explicit null\'s `null`), so it is distinct from an ABSENT
  /// position's `null` FIELD - absent and explicit-null
  /// stay two states (`SPEC.md` amendment 2). A value that is not a
  /// String renders through `toString`; a nested container
  /// (a dynamic key's object value) renders as Dart's map/list
  /// notation until V2 gives the shape an executed rendering rule.
  /// Placeholders are already resolved in this view.
  String? _effectiveTextAt(String pointer) {
    final value = lookupStored(_effective, pointer);
    if (isMissing(value)) return null;
    return value is String ? value : '$value';
  }

  /// The position's provenance, from the CALLER's authorized projection,
  /// then the same presence fallbacks `get` uses: a stored value the walk did
  /// not attribute is `file`, an effective value with no recorded entry
  /// is a materialized `default`, and a position with nothing answers
  /// `absent` (the executed baseline tree spellings).
  AisetTreeOrigin? _originOf(String pointer) {
    final entry =
        authorized.provenance[pointer] ?? (pointer.isEmpty ? authorized.provenance['/'] : null);
    if (entry != null) {
      return AisetTreeOrigin(
        kind: entry.kind.label,
        variable: entry.variable,
        layer: entry.layer,
      );
    }
    if (!isMissing(lookupStored(_stored, pointer))) {
      return const AisetTreeOrigin(kind: 'file');
    }
    if (!isMissing(lookupStored(_effective, pointer))) {
      return const AisetTreeOrigin(kind: 'default');
    }
    return const AisetTreeOrigin(kind: 'absent');
  }

  /// The baseline `_kind_of` partition for the position
  /// (`tree.py:435`, mirrored entry for entry as the V2c
  /// tier-1 parity fix F-V2B-4 asks for, in the baseline's own order of
  /// questions): `undeclared` where no node governs the pointer,
  /// `array` for a declared array, `array_item` for an index under an
  /// array, `dynamic_key` for a dynamically-governed key whose VALUE is an
  /// object and for the dynamically-governed CONTAINER itself
  /// (`additional_children` with no declared children), `object` for every
  /// other object, and `leaf` for everything else. Two consequences the
  /// V2b rows did not have: the CONTAINER carries the label rather than
  /// the scalar entry (`/box/levels` is `dynamic_key`,
  /// `/box/levels/http` is `leaf`), and the root needs no special case
  /// because the baseline asks it the same questions.
  ///
  /// KEPT V1 boundary (reported as F-V2C-3, not silently
  /// changed): the baseline's `_kind_of` has no `union`
  /// branch - a union is `leaf`, then overridden to the matched
  /// alternative's type at `tree.py:161-163` - while this surface reports
  /// a union as a CONTAINER row (`children`, no view text)
  /// because [entry] decides the shape members from the DECLARED
  /// type. Copying the baseline label would make a
  /// union whose matched alternative is an array answer
  /// `array` with no `items`, and one whose alternative is a
  /// scalar answer `leaf` while still listing children.
  /// The label and the shape move together in V3, where the
  /// corpus pins the executed union row; until then the
  /// union keeps `object` exactly as it did in V1/V2b, so no V2b
  /// kind assertion for a union changed.
  AisetTreeKind _kindOf(String pointer, DescriptorNode? declared) {
    if (declared == null) return AisetTreeKind.undeclared;
    if (declared.type == 'array') return AisetTreeKind.array;
    if (pointer.isNotEmpty) {
      final split = splitPointer(pointer);
      final parent = descriptor.nodeAt(split.parentPointer);
      if (parent != null && parent.type == 'array' && isIndexToken(split.token)) {
        return AisetTreeKind.arrayItem;
      }
      if (declared.type == 'object' &&
          parent != null &&
          parent.type == 'object' &&
          parent.additionalChildren != null &&
          !(parent.children?.containsKey(split.token) ?? false)) {
        return AisetTreeKind.dynamicKey;
      }
    }
    if (declared.type == 'object') {
      return declared.additionalChildren != null && declared.children == null
          ? AisetTreeKind.dynamicKey
          : AisetTreeKind.objectNode;
    }
    if (declared.type == 'object' || declared.type == 'union') {
      return AisetTreeKind.objectNode;
    }
    return AisetTreeKind.leaf;
  }

  // -- children and items -----------------------------------------------------

  /// The object children: the requested view's stored keys in FILE
  /// order, then the declared-but-absent children in DECLARATION order at the
  /// end (the executed baseline order).
  ///
  /// A DENIED object lists only its DECLARED children, each denied in turn:
  /// denied is not hidden, but a withheld subtree exposes no
  /// stored key beyond its declared shape. An undeclared stored key under
  /// an open object is reported (`undeclared`) and, having no declaration, is
  /// never descended into.
  /// The MATCHED `union` alternative, when the position is a union, supplies
  /// the DECLARED tail: the alternatives own the key set, so a union
  /// object expands like any other object (the baseline's own `active`
  /// argument, `tree.py:285-325`).
  List<AisetTreeNode> _childrenOf(String pointer, DescriptorNode node, bool denied,
      {DescriptorNode? alternative}) {
    final shape = alternative ?? node;
    final out = <AisetTreeNode>[];
    final emitted = <String>{};
    if (!denied) {
      final viewValue =
          lookupStored(view == AisetTreeView.source ? _stored : _effective, pointer);
      if (isObjectValue(viewValue)) {
        final map = (viewValue! as Map<Object?, Object?>).cast<Object?, Object?>();
        for (final key in map.keys) {
          final childPointer = '$pointer/${escapeToken(key! as String)}';
          emitted.add(key as String);
          out.add(entry(childPointer));
        }
      }
    }
    for (final key in (shape.children ?? const <String, DescriptorNode>{}).keys) {
      if (emitted.contains(key)) continue;
      out.add(entry('$pointer/${escapeToken(key)}'));
    }
    return out;
  }

  /// The array's items in file order, read from the requested view's own tree.
  /// A DENIED array has no visible items: its PATH stays visible as the
  /// denied fragment, and the item count - file data - is not disclosed.
  List<AisetTreeNode> _itemsOf(String pointer, bool denied) {
    if (denied) return const [];
    final viewValue =
        lookupStored(view == AisetTreeView.source ? _stored : _effective, pointer);
    if (!isArrayValue(viewValue)) return const [];
    final items = viewValue! as List<Object?>;
    return [
      for (var index = 0; index < items.length; index++) entry('$pointer/$index'),
    ];
  }

  // -- field metadata ----------------------------------------------------------

  /// The descriptor metadata projection of the governing node, pointer-addressed
  /// for every reader (design A2's honest boundary).
  ///
  /// On a DENIED fragment the F1 strip applies (design A2, the corrected secret
  /// rule): the map keeps ONLY the structural keys `type`, `secret`, `apply`,
  /// and `default`, `enum`, `const`, `description` and `title` (with any
  /// localized-text objects inside them) are REMOVED - a fragment that
  /// reports `accessDenied: true` must not simultaneously report what the
  /// value at that position would be. The strip is denial-scoped: an open
  /// fragment keeps the full projection.
  Map<String, Object?>? _fieldFor(DescriptorNode? declared, bool denied) {
    if (declared == null) return null;
    if (denied) {
      return <String, Object?>{
        'type': declared.type,
        'secret': declared.secret,
        'apply': declared.apply,
      };
    }
    return <String, Object?>{
      'type': declared.type,
      if (declared.hasDefault) 'default': declared.defaultValue,
      if (declared.enumValues != null) 'enum': declared.enumValues,
      if (declared.hasConst) 'const': declared.constValue,
      if (declared.minimum != null) 'minimum': declared.minimum,
      if (declared.maximum != null) 'maximum': declared.maximum,
      if (declared.minLength != null) 'min_length': declared.minLength,
      if (declared.maxLength != null) 'max_length': declared.maxLength,
      if (declared.pattern != null) 'pattern': declared.pattern,
      if (declared.minItems != null) 'min_items': declared.minItems,
      if (declared.maxItems != null) 'max_items': declared.maxItems,
      if (declared.uniqueItems != null) 'unique_items': declared.uniqueItems,
      if (declared.keyPattern != null) 'key_pattern': declared.keyPattern,
      if (declared.keyEnum != null) 'key_enum': declared.keyEnum,
      'required': declared.required,
      'nullable': declared.nullable,
      'secret': declared.secret,
      'read_only': declared.readOnly,
      'apply': declared.apply,
      if (declared.title != null) 'title': declared.title!.resolve(),
      if (declared.description != null) 'description': declared.description!.resolve(),
    };
  }

  // -- comments ------------------------------------------------------------------

  /// The verbatim text of the comments the CST entry at [pointer] OWNS
  /// (leading, mid and trailing; the root takes the document's leading and
  /// trailing comments), or `null` when it owns none or the raw source is
  /// withheld from this caller (the `get` slice rule).
  List<String>? _commentsAt(String pointer) {
    if (!authorized.rawSourceVisible) return null;
    final document = snapshot.document;
    final List<CommentNode> owned;
    if (pointer.isEmpty) {
      owned = [...document.documentComments, ...document.trailingComments];
    } else {
      final split = splitPointer(pointer);
      final ValueNode? parent;
      try {
        parent = document.find(split.parentPointer);
      } on Json5SourceException {
        return null;
      }
      if (parent is ObjectNode) {
        final member = parent.member(split.token);
        if (member == null) return null;
        owned = [
          ...member.leadingComments,
          ...member.midComments,
          ...member.trailingComments,
        ];
      } else if (parent is ArrayNode) {
        final index = indexValue(split.token);
        if (index == null || index >= parent.items.length) return null;
        final item = parent.items[index];
        owned = [...item.leadingComments, ...item.trailingComments];
      } else {
        return null;
      }
    }
    if (owned.isEmpty) return null;
    return [for (final comment in owned) comment.text];
  }

  // -- capabilities -----------------------------------------------------------------

  /// The edit affordances of one OPEN position (a denied fragment already
  /// answered [AisetNodeCapabilities.none] at [entry]).
  ///
  /// The container and removal affordances are not a second truth table: each
  /// one ASKS the write path whether the matching `applyOperations` batch is
  /// accepted at this pointer, through the same seams `authorization.dart`
  /// runs for a staged operation (`_governedNode` + `_authorizeRemoval`
  /// for a removal, `_authorizeAdd` - and through it `_authorizeNewKey` -
  /// for a created key). A promise the
  /// write path refuses and a refusal it accepts are both impossible to
  /// state here (the V2c fixes F-V2B-1, F-V2B-2, F-V2B-3a, F-V2B-3b and
  /// F-V2B-6b). `edit`, `add` and `reorder` stay the conjunctions of
  /// `_authorizeWrite`, `_authorizeAdd` and `_authorizeMove`, and the root
  /// pointer keeps its documented `edit: false`.
  ///
  /// [alternative] is the `union` alternative the stored value matched:
  /// for a union row the candidate keys and the conditional key metadata
  /// are the alternative's, as they are in the baseline
  /// (`tree.py:151-153`), while `edit`/`add`/`remove`/`reorder` stay answered
  /// on the node the pointer resolves to.
  AisetNodeCapabilities _capabilitiesFor(String pointer, DescriptorNode? declared,
      {DescriptorNode? alternative}) {
    // A hooks binding is recognized and never executed (`SPEC.md`
    // amendment 9): the WHOLE subtree reports the unsupported reason with no
    // edit capability - the executed `/hk` answer `{"edit":false,...,
    // "unsupported":"hooks"}`.
    for (final prefix in pointerPrefixes(pointer)) {
      if (governingNode(prefix)?.hooks != null) {
        return AisetNodeCapabilities(
          edit: false,
          add: false,
          remove: false,
          reorder: false,
          addChild: false,
          removeChild: false,
          unsupported: 'hooks',
        );
      }
    }
    final mayWrite = principal.has(AisetPermission.write);
    bool writable(DescriptorNode? node) =>
        node != null &&
        mayWrite &&
        !(node.secret && !principal.has(AisetPermission.editSecret));

    final split = pointer.isEmpty ? null : splitPointer(pointer);
    final parent = split == null ? null : descriptor.nodeAt(split.parentPointer);
    final inArray = parent != null && parent.type == 'array';
    final stored = pointer.isEmpty ? _stored : lookupStored(_stored, pointer);

    // `edit`: this value may be rewritten. The root pointer is not an
    // ordinary edit target. `read_only`/`const` follow `_authorizeWrite`'s
    // conjunctions exactly: the gate refuses a `read_only` write only
    // while the node ADDRESSES a stored position and refuses an ABSENT
    // `const`, so a declared-ABSENT `read_only` child is creatable and this
    // row says `edit: true` for it (D-5, ratified
    // `SPEC_.md` "Compatibility sync with aiset 0.1.1: adopted engine
    // semantics"; the retired F-V2C-4 hint-vs-gate split said
    // `edit: false` while the gate let the `set` through). The
    // presence asked here is the same one `remove` and `exists` ask, and
    // it is the tree-side answer of the gate's `addressesNode` predicate,
    // which agrees with it by
    // construction. The map is a HINT and `applyOperations` stays
    // authoritative (HUI-09); ratified, they now agree.
    final edit = pointer.isNotEmpty &&
        declared != null &&
        !(declared.readOnly && !isMissing(stored)) &&
        !declared.hasConst &&
        writable(declared);

    // `remove`: can the write path remove THIS position from its parent? One
    // probe of the one removal seam a `remove` runs, plus the presence that
    // same operation requires. An array item passes it because
    // the fixed-declared-child refusal is an OBJECT-parent rule (an item's own
    // `read_only`/`const` flags do not block it - the executed item row is
    // `remove: true`), and a key under a `union` passes it for the same
    // structural reason (F-V2B-6b). A declared child of a closed object does
    // not, and neither does an array that is itself such a child
    // (F-V2B-3b: the executed baseline answers `remove: true` for an array
    // container because its tree skips the fixed-declared-child
    // rule for arrays; the write path does not skip it, so the capability
    // stays false here).
    final remove = pointer.isNotEmpty &&
        declared != null &&
        mayWrite &&
        !isMissing(stored) &&
        _removalAccepted(pointer);

    // `reorder`: only an array item moves, and `_authorizeMove` refuses a
    // `read_only` or `const` ARRAY and a secret ITEM without the secret
    // edit permission - the item's own flag, not the array's.
    final reorder =
        declared != null && inArray && !parent.readOnly && !parent.hasConst && writable(declared);

    // `add`: this array accepts an appended item. The append branch of
    // `_authorizeAdd` requires the array to be present in the source the
    // operation edits (an absent array is created with `set`, not appended to)
    // and its creation gate is the ARRAY node's own protections.
    final add = declared != null &&
        declared.type == 'array' &&
        isArrayValue(stored) &&
        !declared.readOnly &&
        !declared.hasConst &&
        writable(declared) &&
        (declared.itemNode != null || (declared.optionNodes?.isNotEmpty ?? false));

    // `add_child`/`remove_child` describe this object CONTAINER and answer the
    // two questions the write path answers for it: could one more key be
    // CREATED here, and is one of the keys the document HAS removable. Neither
    // is the node's own `add`/`remove`, which address THIS position: the
    // pinned `/box/fixed` row is `add_child: true` with `add: false`, and the
    // pinned `/box/levels` row is `remove_child: true` with `remove: false`
    // (`get_tree_test.dart` tests 8 and 10; test 18 attests each `true` as an
    // operation `applyOperations` accepts). The baseline's object `remove_child`
    // asks a DIFFERENT question - whether the container ITSELF is
    // removable from its PARENT (`tree.py` `_parent_allows_removal`), and a
    // top-level pointer has no parent there. Measured on `294f3db`: the
    // same `key_enum` + `additional_children` container reports
    // `remove_child: false` at `/levels` and true at `/box/levels`,
    // while this projection reports true for both because it asks about the
    // container's KEYS. The installed `tree_dyn_enum_subtree` row
    // therefore records `remove_child: false` for its top-level `/levels`
    // container and is NOT evidence for this field.
    var addChild = false;
    var removeChild = false;
    if (declared != null && (declared.type == 'object' || declared.type == 'union')) {
      addChild = mayWrite &&
          _containerAcceptsNewKey(pointer, declared, alternative ?? declared);
      removeChild = mayWrite && _containerHasRemovableKey(pointer);
    }

    // The conditional keys, the baseline's emission rule: `key_options` is a
    // non-empty `key_enum`, `key_pattern` a non-null `key_pattern`, both read
    // off the object that governs dynamic keys - the matched alternative for a
    // union row.
    final keySource = alternative ?? declared;
    final governsKeys =
        keySource != null && (keySource.type == 'object' || keySource.type == 'union');
    final keyOptions =
        governsKeys && (keySource.keyEnum?.isNotEmpty ?? false) ? keySource.keyEnum : null;
    final keyPattern = governsKeys && keySource.keyPattern != null ? keySource.keyPattern : null;

    return AisetNodeCapabilities(
      edit: edit,
      add: add,
      remove: remove,
      reorder: reorder,
      addChild: addChild,
      removeChild: removeChild,
      keyOptions: keyOptions,
      keyPattern: keyPattern,
    );
  }

  /// Whether a `remove` of [childPointer] is accepted: the SAME
  /// `_governedNode` + `_authorizeRemoval` pair the operation stage runs, read
  /// as a yes/no answer. Either refusal shape - the [AisetVeto] of a
  /// position nothing governs, the [AisetFailure] of a protected or fixed one -
  /// answers false. The caller asks the presence precondition separately, which
  /// the seam expresses as its own veto.
  bool _removalAccepted(String childPointer) {
    final (:parentPointer, :token) = splitPointer(childPointer);
    try {
      _authorizeRemoval(
        _governedNode(descriptor, childPointer, parentPointer: parentPointer, token: token),
        _parentNode(descriptor, parentPointer),
        childPointer,
        token: token,
        principal: principal,
      );
    } on AisetVeto {
      return false;
    } on AisetFailure {
      return false;
    }
    return true;
  }

  /// Whether one of the keys the DOCUMENT has under [containerPointer] passes
  /// [_removalAccepted]. A declared child of a closed object never does
  /// (F-V2B-1), a dynamically governed key does, and a key of a `union` value
  /// does because that rule addresses an OBJECT parent (F-V2B-6b).
  bool _containerHasRemovableKey(String containerPointer) {
    for (final key in _storedObjectKeys(containerPointer)) {
      if (_removalAccepted('$containerPointer/${escapeToken(key)}')) return true;
    }
    return false;
  }

  /// Whether an `add` could create a key under [containerPointer]. [container]
  /// is the node the pointer resolves to and [shape] the node whose
  /// declarations name the candidates - the same node for an
  /// object, and the matched `union` alternative for a union row
  /// (F-V2B-6b). Two halves, both the write path's own:
  ///
  /// * the ENUMERABLE names - the shape's declared children and its
  ///   `key_enum` names - each probed through `_authorizeAdd`, the entry
  ///   point the `add` operation runs. A name the document already
  ///   has is not an addable one: the splice creates the key through
  ///   `_createMember`, which refuses a duplicate.
  /// * the open-ended dynamic branch - `additional_children` with
  ///   no closed `key_enum` admits names no enumeration can list (a
  ///   `key_pattern` bounds WHICH names, not whether one
  ///   exists), so the question is the one `_authorizeCreatedValueAt` asks
  ///   of the value such a key would hold. This branch belongs to an OBJECT
  ///   container only: `_authorizeAdd` refuses every key under a `union`,
  ///   so the enumeration above already returns false for one.
  bool _containerAcceptsNewKey(
      String containerPointer, DescriptorNode container, DescriptorNode shape) {
    if (!isObjectValue(lookupStored(_stored, containerPointer))) return false;
    final stored = _storedObjectKeys(containerPointer).toSet();
    for (final name in <String>{...?shape.children?.keys, ...?shape.keyEnum}) {
      // `-` is the append token and not a key name: probing it would
      // ask the array branch instead of the creation gate.
      if (name == appendMarker || stored.contains(name)) continue;
      if (_keyCreatable(containerPointer, name)) return true;
    }
    if (container.type != 'object') return false;
    final dynamic = shape.additionalChildren;
    final enumKeys = shape.keyEnum;
    if (dynamic == null || (enumKeys != null && enumKeys.isNotEmpty)) return false;
    try {
      _authorizeCreatedValueAt(dynamic, containerPointer, principal);
    } on AisetVeto {
      return false;
    } on AisetFailure {
      return false;
    }
    return true;
  }

  /// Whether `add` of the new key [name] under [containerPointer] is
  /// accepted: the ONE entry point the `add` operation
  /// runs, `_authorizeAdd`, asked about that exact pointer. Its container
  /// dispatch is part of the answer and not an implementation detail: a
  /// `union` is refused `Cannot add to union at '<pointer>'` and an array is
  /// refused unless the `-` append token is used, so a union row reports
  /// `add_child: false` even when its matched alternative declares an absent
  /// fillable child (the executed baseline's tree asks the ALTERNATIVE
  /// and promises an operation its own `add` refuses - see the
  /// report).
  ///
  /// [probeDocument] stands in for the source the operation edits:
  /// `_authorizeAdd` reads the document ONLY on the append branch
  /// (`addressesNode(document, containerPointer)`), and a probed key
  /// pointer never spells the `-` token, so the
  /// dispatch and creation gates this probe asks are pure
  /// descriptor-and-principal questions.
  bool _keyCreatable(String containerPointer, String name) {
    try {
      _authorizeAdd(
          _probeDocument, descriptor, '$containerPointer/${escapeToken(name)}', principal);
    } on AisetVeto {
      return false;
    } on AisetFailure {
      return false;
    }
    return true;
  }

  /// The inert source `_authorizeAdd` is probed against; see [_keyCreatable].
  static final Json5Document _probeDocument = Json5Document('{}', origin: 'capability-probe');

  /// The keys [pointer] holds in the STORED tree - the tree the write path
  /// edits. Empty for an absent or non-object position.
  List<String> _storedObjectKeys(String pointer) {
    final value = pointer.isEmpty ? _stored : lookupStored(_stored, pointer);
    if (!isObjectValue(value)) return const [];
    return [for (final key in (value! as Map<Object?, Object?>).keys) key! as String];
  }
}
