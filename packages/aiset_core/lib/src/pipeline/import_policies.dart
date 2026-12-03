part of 'pipeline.dart';

/// What an Import does with a document node the registered descriptor does not
/// declare (`SPEC_.md` "Optional import policy: undeclared
/// keys may be dropped or kept by host choice", `proposal_2.md` P1).
///
/// The `unknownNodes` parameter of [AisetService.importDocument] defaults to
/// [reject], which is the shipped behavior: the strict validation of the
/// incoming text reports an `undeclared_field` issue for the key and the whole
/// import is refused. A host that wants the edges of an externally edited file
/// handled by the import instead of by a refusal passes [drop] or [keep]
/// explicitly.
enum ImportUnknownNodes {
  /// Refuse the import when the incoming document holds a key the descriptor
  /// does not declare. The default, and exactly the shipped behavior.
  reject('reject'),

  /// Remove each undeclared node before the candidate is constructed. A
  /// whole-document replacement splices the member out of the incoming bytes
  /// with `applyRemove`, so the comments and layout of every other line
  /// survive byte-for-byte. A merged import filters the merged tree, because
  /// the merged candidate is re-encoded from that tree anyway and only a
  /// tree-level filter also covers the stored side of the candidate.
  /// The pointers dropped are reported, by pointer only.
  drop('drop'),

  /// Store the undeclared nodes as part of the candidate. Only the
  /// `undeclared_field`/`undeclared_path` issues of the candidate checks
  /// are relaxed; every other validation rule and every `read_only`/`const`/
  /// `secret` boundary still applies. The pointers kept are reported, by
  /// pointer only.
  ///
  /// A kept undeclared key is exactly the state an externally edited file
  /// already produces: a LATER ordinary [AisetService.applyOperations]
  /// commit still refuses on it until the key is dropped (Doctor's
  /// `drop_unknown`) or declared by the descriptor. The relaxation belongs to
  /// this reviewed import, not to the document.
  keep('keep');

  const ImportUnknownNodes(this.label);

  /// The name accepted on the wire, and the only part of the value a review
  /// digest renders. There is deliberately no `tryParse`: nothing
  /// reads a policy name off a wire today, and a parser that no caller needs
  /// would be an unpinned second definition of this enum's grammar.
  final String label;
}

/// The digest of the policy inputs an Import review binds to (`SPEC_.md`: "the
/// chosen policy value participates in the review binding" and
/// "the host map's exact content participates in the review binding").
///
/// The digest covers the [ImportUnknownNodes] name and every entry of the host
/// fill map with its exact value text, so a confirmation cannot be replayed
/// under a different policy than the one the preview answered with. It never
/// covers the outcome lists: what a policy actually dropped, kept or filled is
/// DERIVED from the policy inputs and from the base the revision CAS already
/// binds, so it needs no binding of its own.
///
/// The digest is `null` exactly while no policy is in effect, i.e. for
/// [ImportUnknownNodes.reject] with no fill map. That combination is the
/// shipped call shape, so a pre-feature token (which carries no digest) and a
/// default-mode confirmation agree — the compatibility obligation — while a
/// token issued by a policy preview is refused against a default confirmation,
/// and a default-mode token against a policy confirmation.
abstract final class AisetImportPolicyDigest {
  /// The policy digest of [unknownNodes] plus the host fill [fillMissing]
  /// entries, or `null` when no policy is in effect.
  ///
  /// Entries are sorted by pointer and rendered through [revisionOfCanonical],
  /// so two hosts that built the same map in a different insertion order agree
  /// on the digest.
  ///
  /// The map's PRESENCE is bound explicitly by `fillMissingSupplied`,
  /// not only through its entries: an empty map switches the
  /// declared-default pass ON (`_ImportPolicyRun.inactive`) while its absence
  /// leaves it OFF, and a canonical rendering of a map's entries cannot tell
  /// those two calls apart — `{}` and `null` would otherwise digest
  /// identically and a preview reviewed with one could be confirmed
  /// under the other, writing bytes the review never saw
  /// (`SPEC_.md`: the token "binds the map (or its absence)").
  static String? of({
    required ImportUnknownNodes unknownNodes,
    Map<String, String>? fillMissing,
  }) {
    if (unknownNodes == ImportUnknownNodes.reject && fillMissing == null) return null;
    final pointers = (fillMissing?.keys ?? const <String>[]).toList()..sort();
    return revisionOfCanonical({
      'unknownNodes': unknownNodes.label,
      'fillMissingSupplied': fillMissing != null,
      'fillMissing': [
        for (final pointer in pointers) {'pointer': pointer, 'value': fillMissing![pointer]},
      ],
    });
  }
}

/// What the undeclared-node policy and the `replaceDocument`
/// fill stage did to the INCOMING document of one import.
///
/// Produced by [_ImportPolicyRun]. The default-mode instance
/// ([_ImportPolicyOutcome.untouched]) is the whole no-op: the caller's incoming
/// text is used as it stands and every report list is empty. A
/// MERGED import's fill is not in here — it runs on the candidate, so
/// its two lists come from [_applyCandidateImportPolicy].
final class _ImportPolicyOutcome {
  /// The outcome of a call that passed neither policy. `const`, so the default
  /// path allocates nothing and cannot change a byte.
  const _ImportPolicyOutcome.untouched()
      : modifiedSourceText = null,
        droppedFromIncoming = const [],
        filledFromHost = const [],
        filledFromDefault = const [];

  /// The outcome of a call whose policy section ran.
  _ImportPolicyOutcome._({
    required this.modifiedSourceText,
    required List<String> droppedFromIncoming,
    required List<String> filledFromHost,
    required List<String> filledFromDefault,
  })  : droppedFromIncoming = List<String>.unmodifiable(droppedFromIncoming),
        filledFromHost = List<String>.unmodifiable(filledFromHost),
        filledFromDefault = List<String>.unmodifiable(filledFromDefault);

  /// The incoming text after the CST-level drop and fill, or `null` when the
  /// policy changed no byte of the caller's text. A whole-document replacement
  /// takes its verbatim candidate from this text when it is non-null; a merged
  /// import merges the tree parsed from it.
  final String? modifiedSourceText;

  /// The undeclared pointers of the INCOMING document that the drop policy
  /// removed — spliced out of its TEXT, for both modes: a
  /// replacement stores that text verbatim, and a merge is handed the same
  /// modified text as its incoming input. The STORED side of a
  /// merged candidate is cleaned separately, on the merged tree, and
  /// reported through [_applyCandidateImportPolicy]'s own
  /// `dropped` list — see [_ImportPolicyRun._applyDrops].
  final List<String> droppedFromIncoming;

  /// Pointers the fill policy materialized from the host map.
  final List<String> filledFromHost;

  /// Pointers the fill policy materialized from a declared `default`.
  final List<String> filledFromDefault;

}

/// The import-policy section of one [AisetService.importDocument] call: the
/// undeclared-node policy, the host fill policy, and the pointer lists both
/// report (`SPEC_.md` "Optional import policy: …", `proposal_2.md` P1).
///
/// [incomingUndeclared] are the error issues of the validation the caller
/// already ran on the INCOMING text whose rule is `undeclared_field` or
/// `undeclared_path` — the validator owns the answer to "which key does the
/// descriptor not declare", including the `additional_children` and
/// `key_enum`/`key_pattern` governance rules. Each issue names the
/// OUTERMOST key of an undeclared subtree.
///
/// The fixed order:
///
///  1. collect the undeclared pointer paths of the incoming document;
///  2. splice the drops out of the incoming text — deepest parent first,
///     so the verbatim candidate of a replacement stops holding them
///     and a merge is handed the cleaned text as its incoming input;
///  3. for a `replaceDocument`, run EVERY fill pre-check against the
///     post-drop incoming parse — pointer validity, declaredness, the
///     `read_only`/`const`/`secret` trio, the array-index rule, the
///     parent-chain rule and the creation-only rule — all of them value-free
///     and pointer-only, then report the first host value that does not parse
///     only after every pointer/boundary/permission refusal had its chance,
///     then plan the declared-default pass, and only then splice the fills,
///     each one `applyAdd` — the same CST creation an ordinary staged
///     operation performs, so the bytes land the same way;
///  4. for a `merge`, no fill runs here at all: the merged candidate is the
///     tree that will be stored, so the fill is planned and applied
///     against it in [_applyCandidateImportPolicy].
///
/// Because no fill splice happens before every pre-check passed, a refused
/// policy leaves the incoming text byte-identical; and because the whole
/// section is skipped when no policy is in effect, the default path is
/// untouched.
///
/// Nothing here writes: the caller's own gates, probe, candidate re-validation
/// and the single [_commit] site are unchanged.
final class _ImportPolicyRun {
  /// Captures the inputs of one policy section.
  _ImportPolicyRun({
    required this.documentId,
    required this.descriptor,
    required this.sourceText,
    required this.mode,
    required this.unknownNodes,
    required this.fillMissing,
    required this.incomingUndeclared,
    required this.principal,
  });

  final String documentId;
  final CompiledDescriptor descriptor;
  final String sourceText;

  /// Which candidate this call builds, and therefore which tree a fill is
  /// planned against: a replacement's candidate IS the (policy-spliced)
  /// incoming text, so its fill runs here; a merge's candidate is the re-encoded
  /// merged tree, so its fill runs there instead — see [_applyReplaceFills].
  final ImportMode mode;

  final ImportUnknownNodes unknownNodes;
  final Map<String, String>? fillMissing;
  final List<AisetIssue> incomingUndeclared;
  final Principal principal;

  /// Whether the caller passed neither policy, so the section is a no-op and
  /// the pipeline runs on the caller's text exactly as shipped.
  static bool inactive(ImportUnknownNodes unknownNodes, Map<String, String>? fillMissing) =>
      unknownNodes == ImportUnknownNodes.reject && fillMissing == null;

  /// The text after the drop splices, and the tree parsed from it, which
  /// every fill pre-check answers "is this node missing?" against.
  String _incomingText = '';
  Object? _incomingTree;

  /// The outermost undeclared paths of the incoming document.
  final List<List<String>> _undeclaredRoots = [];

  /// The drop paths actually spliced out of the incoming text, with every
  /// pointer of the subtree each removal took away.
  final List<String> _dropped = [];

  /// The pointers this stage filled from the host map, and from a declared
  /// `default`. The scheduled writes themselves are held by
  /// [_ImportFillChecks].
  ///
  /// Only a `replaceDocument` import fills here: its candidate IS the
  /// incoming text. A merge fills its candidate, in
  /// [_applyCandidateImportPolicy], and leaves these empty.
  final List<String> _filledFromHost = [];
  final List<String> _filledFromDefault = [];

  /// Runs the section. [failure] is set and nothing was changed when
  /// a policy refused; [outcome] carries the modified text and the
  /// pointer reports otherwise.
  ({AisetFailure? failure, _ImportPolicyOutcome outcome}) run() {
    final Json5Document document;
    try {
      document = Json5Document(sourceText, origin: documentId);
    } on Json5SourceException catch (error) {
      // The caller's validation stage refused an unreadable source before this
      // point, because a parse error is covered by no policy; answered as the
      // pipeline answers it, never as a silent no-op.
      return (
        failure: AisetFailure(
          AisetErrorCode.parseError,
          error.message,
          issues: [AisetIssue(rule: 'parse', path: '', message: error.message)],
        ),
        outcome: const _ImportPolicyOutcome.untouched()
      );
    }
    _incomingText = sourceText;
    _incomingTree = document.storedValue();
    _collectUndeclaredRoots();
    final dropFailure = _applyDrops();
    final writeFailure = dropFailure ?? _applyReplaceFills();
    final policyFailure = dropFailure ?? writeFailure;
    if (policyFailure != null) {
      return (failure: policyFailure, outcome: const _ImportPolicyOutcome.untouched());
    }
    return (
      failure: null,
      outcome: _ImportPolicyOutcome._(
        modifiedSourceText: _incomingText == sourceText ? null : _incomingText,
        droppedFromIncoming: _dropped,
        filledFromHost: _filledFromHost,
        filledFromDefault: _filledFromDefault,
      )
    );
  }

  /// The undeclared pointer paths the incoming validation named, deduplicated.
  void _collectUndeclaredRoots() {
    for (final issue in incomingUndeclared) {
      if (!_isUndeclaredIssue(issue)) continue;
      final tokens = _policyPointerTokens(issue.path);
      if (tokens == null) continue;
      if (_undeclaredRoots.any((kept) => _samePolicyTokens(kept, tokens))) continue;
      _undeclaredRoots.add(tokens);
    }
  }

  /// The drop splice out of the INCOMING TEXT, for both modes.
  ///
  /// A drop is a REMOVAL of bytes the descriptor does not govern, so it
  /// crosses no `read_only`/`const`/`secret` boundary of its own: an undeclared
  /// key has no declaration to protect it, and the splice never touches a
  /// neighbouring byte.
  ///
  /// The splice runs on the incoming TEXT in both modes: a replacement
  /// stores the spliced bytes verbatim, so the splice IS its candidate, and a
  /// merge is handed the spliced text as its incoming input, so the merged
  /// candidate never grows the undeclared key the import brought in. A merged
  /// candidate can still hold an undeclared key the STORED document already
  /// had, and decision 4d asks the drop to cover that side too; that half runs
  /// on the merged tree, under its own boundary guard — see
  /// [_applyCandidateImportPolicy].
  ///
  /// For a replacement the splice needs no new boundary code of its own:
  /// the undeclared key of a `read_only` or `secret` ANCESTOR is governed by
  /// that ancestor (that is precisely what makes the validator report it as
  /// undeclared while the boundary walk governs it), so removing it turns
  /// into a DELETION of a protected position, and the shipped replacement gates
  /// refuse it — [_firstReadOnlyChange] with `forbidDeletion: true` and
  /// [_firstSecretDeletion] — exactly as they refuse any other replacement that
  /// removes one.
  AisetFailure? _applyDrops() {
    if (unknownNodes != ImportUnknownNodes.drop) return null;
    if (_undeclaredRoots.isEmpty) return null;
    final order = _dropOrder();
    // The report is taken from the PRE-drop parse: every pointer of each
    // removed subtree, as the incoming document held it.
    _dropped.addAll(_subtreePointers(_incomingTree, order));
    for (final tokens in order) {
      final pointer = pointerOfTokens(tokens);
      final String spliced;
      try {
        spliced = Json5Document(_incomingText, origin: documentId).applyRemove(pointer);
      } on Json5SourceException catch (error) {
        // The splice mechanism refused a position the validator named: an
        // honest refusal with nothing written.
        return AisetFailure(
          AisetErrorCode.badRequest,
          'The drop policy could not remove the undeclared node',
          detail: 'Path \'$pointer\'',
          issues: [AisetIssue(rule: 'import_policy', path: pointer, message: error.message)],
        );
      }
      if (spliced == _incomingText) {
        // A splice that changed nothing would silently keep the key.
        return AisetFailure(
          AisetErrorCode.badRequest,
          'The drop policy could not remove the undeclared node',
          detail: 'Path \'$pointer\'',
        );
      }
      _incomingText = spliced;
    }
    _dropped.sort();
    final reread = _storedTreeOf(_incomingText);
    if (reread.failure != null) return reread.failure;
    _incomingTree = reread.tree;
    return null;
  }

  /// The drop order: outermost subtrees only (a nested report inside a selected
  /// subtree is the same removal and the outer splice carries it out), deepest
  /// parent first so an inner container is emptied before a shallower sibling
  /// member is spliced out.
  List<List<String>> _dropOrder() {
    final sorted = [..._undeclaredRoots]
      ..sort((a, b) {
        final byLength = a.length.compareTo(b.length);
        if (byLength != 0) return byLength;
        return pointerOfTokens(a).compareTo(pointerOfTokens(b));
      });
    final outermost = <List<String>>[];
    for (final tokens in sorted) {
      if (outermost.any((kept) => _policyDescends(tokens, kept))) continue;
      outermost.add(tokens);
    }
    return outermost
      ..sort((a, b) {
        if (a.length != b.length) return b.length.compareTo(a.length);
        return pointerOfTokens(b).compareTo(pointerOfTokens(a));
      });
  }

  /// The whole fill step of a `replaceDocument` import: plan every
  /// host entry and the declared-default pass against the POST-DROP
  /// INCOMING tree, then splice each planned write into that same text with
  /// `applyAdd` — the same CST creation an ordinary staged operation performs,
  /// so the bytes land the same way.
  ///
  /// A replacement's candidate IS the incoming source, so the incoming
  /// tree is exactly the tree that will be stored: the creation-only rule
  /// (F-P2-01) and the two reported lists are decided on what the import
  /// actually writes. A MERGED import runs no fill here at all: its
  /// candidate is the re-encoded MERGED tree, which can discard the write,
  /// so planning against the incoming side could report a fill that never
  /// lands. A merge's fill is planned against the merged candidate, by
  /// [_mergeCandidateFill].
  ///
  /// Because every pre-check runs before the first splice, a refused
  /// policy leaves the incoming text byte-identical, and no host value is
  /// inspected beyond "does it parse".
  AisetFailure? _applyReplaceFills() {
    final host = fillMissing;
    if (host == null || mode == ImportMode.merge) return null;
    final checks = _ImportFillChecks(descriptor: descriptor, principal: principal);
    final failure =
        checks.plan(host: host, tree: _incomingTree, stage: 'the incoming document');
    if (failure != null) return failure;
    _filledFromHost.addAll(checks.fromHost);
    _filledFromDefault.addAll(checks.fromDefault);
    final spliced = _splicePolicyFills(documentId, checks.writes, _incomingText);
    if (spliced.failure != null) return spliced.failure;
    _incomingText = spliced.text!;
    return null;
  }

  /// The post-drop tree of [text] (P2-06).
  ///
  /// A parse failure is impossible for text the splice engine itself
  /// produced, and it is answered as an explicit
  /// failure rather than as a `null` tree: a `null`
  /// makes every later "is this node missing?" answer "yes", so a drop
  /// would report success while the fills refuse for the wrong
  /// reason — a silently simulated success.
  ({Object? tree, AisetFailure? failure}) _storedTreeOf(String text) {
    try {
      return (tree: Json5Document(text, origin: documentId).storedValue(), failure: null);
    } on Json5SourceException catch (error) {
      return (
        tree: null,
        failure: AisetFailure(
          AisetErrorCode.internalError,
          'The import policy could not re-read the source it produced',
          issues: [AisetIssue(rule: 'import_policy', path: '', message: error.message)],
        )
      );
    }
  }
}

/// One CST write the fill policy performs.
final class _PolicyFill {
  const _PolicyFill({required this.pointer, required this.valueText});

  /// The canonical pointer text written, and reported.
  final String pointer;

  /// The JSON5 value text, spliced verbatim: the bytes the host passed are the
  /// bytes the candidate holds (source fidelity).
  final String valueText;
}

/// The fill pre-checks, run identically for the two policy stages so
/// one rule cannot mean two different things: the
/// `replaceDocument` stage asks them of the post-drop INCOMING tree (that
/// text IS the candidate) and the `merge` stage asks them of the
/// post-drop MERGED CANDIDATE (that tree is what will be stored).
/// [plan] fills the host map against [tree] and then schedules the
/// declared-default pass for every node [tree] still omits.
///
/// Every refusal names a pointer and never a value (SEC-01), and the fixed
/// order is: pointer validity → declaredness → the §12 boundary trio →
/// the array-index rule → the parent-chain rule → the creation-only rule
/// (F-P2-01) → value parsability. Because nothing is written until
/// [plan] has answered `null`, a refused policy changes no byte.
final class _ImportFillChecks {
  _ImportFillChecks({required this.descriptor, required this.principal});

  final CompiledDescriptor descriptor;
  final Principal principal;

  /// The writes to perform: declared defaults first, then the host
  /// entries. The two never address the same pointer, because the default pass
  /// skips every pointer the host map names — the map OVERRIDES the declared
  /// default there, and the write is reported as filled from the host only.
  final List<_PolicyFill> writes = [];

  /// The pointers filled from the host map, and from a declared default.
  final List<String> fromHost = [];
  final List<String> fromDefault = [];

  /// The pointers whose host value text is not a single JSON5 value.
  final List<String> invalidValues = [];

  /// Plans the whole fill of one stage against [tree]; [stage] names that tree
  /// in a refusal so the message says which document the node is already in.
  AisetFailure? plan({
    required Map<String, String> host,
    required Object? tree,
    required String stage,
  }) {
    final hostPointers = host.keys.toList()..sort();
    final planned = <List<String>>[];
    for (final pointer in hostPointers) {
      final failure = _checkHostFill(pointer, host[pointer]!, tree, planned, stage);
      if (failure != null) return failure;
    }
    if (invalidValues.isNotEmpty) {
      invalidValues.sort();
      return _invalidFillValue(invalidValues.first);
    }
    final defaultFailure = _planDefaultFills(hostPointers.toSet(), tree);
    if (defaultFailure != null) return defaultFailure;
    for (final tokens in planned) {
      final pointer = pointerOfTokens(tokens);
      writes.add(_PolicyFill(pointer: pointer, valueText: host[pointer]!));
      fromHost.add(pointer);
    }
    fromHost.sort();
    fromDefault.sort();
    return null;
  }

  /// The host-entry pre-checks, in the order the policy fixes.
  AisetFailure? _checkHostFill(
    String pointer,
    String valueText,
    Object? tree,
    List<List<String>> planned,
    String stage,
  ) {
    final tokens = _policyPointerTokens(pointer);
    if (tokens == null) {
      return AisetFailure(
        AisetErrorCode.badRequest,
        'A fill pointer of the import fill policy is not a valid JSON Pointer',
        detail: 'Path \'$pointer\'',
      );
    }
    final canonical = pointerOfTokens(tokens);
    final declared = descriptor.nodeAt(canonical);
    if (declared == null) {
      return AisetFailure(
        AisetErrorCode.badRequest,
        'The fill policy addresses a path the descriptor does not declare',
        detail: 'Path \'$pointer\' is not declared',
      );
    }
    final boundary = _fillBoundaryFailure(canonical, declared);
    if (boundary != null) return boundary;
    if (!_policyAllKeyTokens(tokens)) {
      // A fill creates a MISSING declared node, which is an object key.
      // An array index addresses an item position of an existing
      // array, not a node the document omits: the array as a whole is
      // fillable at its own key pointer, an element is not. The rule is
      // deliberately judged by the SHAPE of the host pointer and
      // not by the position it happens to land on: a pointer that
      // parses as an index is never a creatable declared child,
      // whatever the document holds there today.
      return AisetFailure(
        AisetErrorCode.badRequest,
        'The fill policy addresses an array index; a fill creates a missing '
            'declared node, which is an object key',
        detail: 'Path \'$canonical\'',
      );
    }
    final parent = tokens.sublist(0, tokens.length - 1);
    if (!isObjectValue(_policyValueAt(tree, parent))) {
      // Fill is not recursive tree-building: only a direct child of an
      // existing object container is fillable.
      return AisetFailure(
        AisetErrorCode.badRequest,
        'The fill policy addresses a node whose parent object is not in $stage',
        detail: 'Path \'$canonical\' has no parent object in the document',
      );
    }
    if (_policyHoldsValue(tree, tokens)) {
      return AisetFailure(
        AisetErrorCode.badRequest,
        'The fill target already has a value in $stage',
        detail: 'Path \'$canonical\' already has a value',
      );
    }
    if (!_valueTextParses(valueText)) {
      invalidValues.add(canonical);
      return null;
    }
    planned.add(tokens);
    return null;
  }

  /// The §12 boundary trio at a fill target, exactly as the ordinary write path
  /// asks it: `read_only` and `const` are nobody's to write, and a `secret`
  /// needs `editSecret`. The detail is pointer-only (SEC-01).
  ///
  /// This gate holds for a `dryRun` preview too: the preview is where the host
  /// learns its map cannot be applied, and a refusal that writes nothing is
  /// the honest preview of a fill that could never be committed.
  AisetFailure? _fillBoundaryFailure(String pointer, DescriptorNode node) =>
      boundary(pointer, node, principal);

  /// The boundary answer itself, as a static so every stage of the
  /// policy asks the identical question.
  static AisetFailure? boundary(String pointer, DescriptorNode node, Principal principal) {
    if (node.readOnly) {
      return AisetFailure(
        AisetErrorCode.forbidden,
        'The fill policy writes a read-only path and §12 checks the read_only '
            'boundary on import',
        detail: 'Path \'$pointer\' is read-only',
      );
    }
    if (node.hasConst) {
      return AisetFailure(
        AisetErrorCode.forbidden,
        'The fill policy writes a const-declared path and §12 checks the const '
            'boundary on import',
        detail: 'Path \'$pointer\' is const-declared',
      );
    }
    if (node.secret && !principal.has(AisetPermission.editSecret)) {
      return AisetFailure(
        AisetErrorCode.secretAccessDenied,
        'The fill policy writes a secret value and the principal lacks the '
            '${AisetPermission.editSecret} permission',
        detail: 'Path \'$pointer\' is a secret subtree',
      );
    }
    return null;
  }

  /// The declared-default pass: materialize the `default` of every declared
  /// node [tree] omits, walking the descriptor.
  ///
  /// The pass runs when the host supplied the fill parameter AT ALL — even for
  /// pointers the map does not name — because "missing nodes are filled from
  /// what the host passed, and if it passed nothing, from the default" is the
  /// requirement's second half. A pointer the host map names is skipped here:
  /// the map overrides the declared default there.
  ///
  /// Only a node whose PARENT OBJECT exists in [tree] is materialized; the
  /// rest simply stay absent and are not reported as filled. A skipped node
  /// that was `required` is refused by the strict candidate check that
  /// follows, exactly as today.
  ///
  /// A target whose declaration says `read_only`, `const` or `secret` REFUSES
  /// like a host entry: the pass never silently writes into a protected
  /// position, and never silently skips one it may not touch.
  AisetFailure? _planDefaultFills(Set<String> hostPointers, Object? tree) {
    final pending = <List<String>>[];
    void descend(DescriptorNode node, List<String> path) {
      if (node.type != 'object') return;
      final children = node.children;
      if (children == null || children.isEmpty) return;
      if (!isObjectValue(_policyValueAt(tree, path))) return;
      children.forEach((name, child) {
        final childPath = [...path, name];
        final pointer = pointerOfTokens(childPath);
        if (child.hasDefault &&
            !hostPointers.contains(pointer) &&
            _policyAllKeyTokens(childPath) &&
            !_policyHoldsValue(tree, childPath)) {
          pending.add(childPath);
        }
        if (child.type == 'object') descend(child, childPath);
      });
    }

    descend(descriptor.root, const []);
    for (final path in pending) {
      final pointer = pointerOfTokens(path);
      final node = descriptor.nodeAt(pointer);
      if (node == null) continue;
      final boundary = _fillBoundaryFailure(pointer, node);
      if (boundary != null) return boundary;
      final text = _defaultAsValueText(node.defaultValue);
      if (text == null) continue; // no stored form: the node stays absent
      writes.add(_PolicyFill(pointer: pointer, valueText: text));
      fromDefault.add(pointer);
    }
    return null;
  }

  /// Whether [valueText] holds exactly one JSON5/template value. The text
  /// itself is never echoed into a refusal (SEC-01).
  bool _valueTextParses(String valueText) {
    try {
      Json5Document(valueText, origin: '<fill>');
      return true;
    } on Json5SourceException {
      return false;
    }
  }

  AisetFailure _invalidFillValue(String pointer) => AisetFailure(
        AisetErrorCode.badRequest,
        'A fill value of the import fill policy is not a single JSON5 value',
        detail: 'Path \'$pointer\'',
        issues: [
          AisetIssue(
              rule: 'import_policy', path: pointer, message: 'The fill value does not parse')
        ],
      );
}

/// The `replaceDocument` fill splices: each planned
/// [_PolicyFill] becomes one [Json5Document.applyAdd] on [text] — the same CST
/// creation an ordinary staged operation performs, so the bytes land the same
/// way, and the host's value text is written verbatim
/// into the source the replacement stores. A merged import writes its
/// fills into the candidate tree instead — see [_mergeCandidateFill].
///
/// A splice that changes no byte is refused rather than accepted: the caller
/// is about to report the pointer as filled, and a write that did not happen
/// must never be reported as a success. It cannot happen for a plan judged
/// against the same tree [text] renders, which is exactly why the
/// MERGE stage plans against its candidate and not against the
/// incoming document.
({String? text, AisetFailure? failure}) _splicePolicyFills(
  String documentId,
  List<_PolicyFill> fills,
  String text,
) {
  const target = 'the incoming source';
  var splicedText = text;
  for (final fill in fills) {
    final String spliced;
    try {
      spliced =
          Json5Document(splicedText, origin: documentId).applyAdd(fill.pointer, fill.valueText);
    } on Json5SourceException catch (error) {
      return (
        text: null,
        failure: AisetFailure(
          error.code,
          'The fill policy could not write the value into $target',
          detail: 'Path \'${fill.pointer}\'',
          issues: [AisetIssue(rule: 'import_policy', path: fill.pointer, message: error.message)],
        )
      );
    }
    if (spliced == splicedText) {
      return (
        text: null,
        failure: AisetFailure(
          AisetErrorCode.badRequest,
          'The fill policy could not write the value into $target',
          detail: 'Path \'${fill.pointer}\'',
        )
      );
    }
    splicedText = spliced;
  }
  return (text: splicedText, failure: null);
}

/// The candidate half of the undeclared policy, run on the tree the §12
/// candidate construction produced.
///
/// Two jobs, each belonging to exactly one policy:
///
///  * [ImportUnknownNodes.drop] of a MERGED import: the merged candidate
///    is re-encoded by `_encodeStoredTree` anyway, so filtering
///    the merged tree before that encoding is exact, and it is the only
///    place the STORED side of the candidate can be cleaned
///    (`proposal_2.md` decision 4d). The incoming side was
///    already spliced out of the text the merge was
///    given, so the two halves together make the merged candidate
///    free of undeclared keys, as the replacement's
///    spliced text already is.
///
///    A stored-side removal is a DELETION, and the shipped
///    gates excuse omission for a merge (amendment 45's "the
///    merge never drops a key" — an excuse this
///    policy deliberately stops honoring), so the filter
///    asks the §12 boundary about every position it is
///    about to remove: a position governed as
///    `read_only` is refused `FORBIDDEN` and one governed as
///    `secret` needs `editSecret` (`SECRET_ACCESS_DENIED`); a
///    `const` clash is caught by the strict candidate
///    check itself. Without that
///    guard the drop would be a way to destroy a stored
///    secret-subtree or read-only-subtree key that no other
///    merged path can reach, which is a weakened
///    boundary and is not what the policy asks for.
///
///  * [ImportUnknownNodes.keep]: the candidate is what gets stored, so
///    the pointers the import retained are the CANDIDATE's, and only
///    the two undeclared-key rules leave the failure set.
///
///  * The `fillMissing` map of a MERGED import: the fill is
///    planned and applied HERE, against the merged candidate, and not
///    against the incoming document. The merge is what decides whether
///    a write survives — a base-priority merge keeps the
///    stored value at a collision and an
///    update-priority merge keeps the incoming one — so an incoming-side
///    plan could report a fill the candidate does not contain (a silently inert
///    policy) or write over a value the document already had (what
///    F-P2-01 forbids). Judged against the final
///    candidate, the creation-only rule, the declared-default pass and the two
///    reported lists all say what the policy DID. A
///    `replaceDocument` import fills the incoming text instead, in
///    [_ImportPolicyRun._applyReplaceFills], because there the candidate IS
///    that text.
///
/// Returns the final candidate tree and text, the refusal, and the pointers
/// the policies acted on.
({
  Object? tree,
  String text,
  AisetFailure? failure,
  List<String> dropped,
  List<String> kept,
  List<String> filledFromHost,
  List<String> filledFromDefault,
}) _applyCandidateImportPolicy({
  required AisetDocumentRegistration registration,
  required Limits limits,
  required ImportUnknownNodes unknownNodes,
  required ImportMode mode,
  required Map<String, String>? fillMissing,
  required Object? storedTree,
  required Principal principal,
  required Object? candidateTree,
  required String candidateText,
}) {
  var tree = candidateTree;
  var text = candidateText;
  var dropped = const <String>[];
  if (unknownNodes == ImportUnknownNodes.drop && mode == ImportMode.merge) {
    final roots = _undeclaredRootsOf(_resolveAndValidate(tree, registration, limits));
    if (roots.isNotEmpty) {
      final boundary = _mergedDropBoundaryFailure(
        descriptor: registration.descriptor,
        storedTree: storedTree,
        roots: roots,
        principal: principal,
      );
      if (boundary != null) {
        return (
          tree: tree,
          text: text,
          failure: boundary,
          dropped: const [],
          kept: const [],
          filledFromHost: const [],
          filledFromDefault: const [],
        );
      }
      // Every pointer of each removed subtree, as the candidate held it.
      dropped = _subtreePointers(tree, roots);
      tree = _filterUndeclaredTrees(tree, roots);
      text = _encodeStoredTree(tree);
    }
  }
  var filledFromHost = const <String>[];
  var filledFromDefault = const <String>[];
  if (fillMissing != null && mode == ImportMode.merge) {
    final fill = _mergeCandidateFill(
      registration: registration,
      host: fillMissing,
      principal: principal,
      tree: tree,
    );
    if (fill.failure != null) {
      // A refused fill writes nothing, and the caller
      // refuses the whole import, so no candidate reaches the store;
      // the tree handed back is the one BEFORE the fill and is
      // discarded with the failure.
      return (
        tree: tree,
        text: text,
        failure: fill.failure,
        dropped: const [],
        kept: const [],
        filledFromHost: const [],
        filledFromDefault: const [],
      );
    }
    tree = fill.tree;
    text = fill.encoded!;
    filledFromHost = fill.fromHost;
    filledFromDefault = fill.fromDefault;
  }
  final kept = unknownNodes == ImportUnknownNodes.keep
      ? _subtreePointers(tree, _undeclaredRootsOf(_resolveAndValidate(tree, registration, limits)))
      : const <String>[];
  // The candidate re-check belongs to the UNDECLARED policy:
  // `keep` relaxes two rules and `drop` rewrites the tree, so the
  // filtered candidate has to be checked here, before the gates.
  // A call whose undeclared policy is the default `reject` (a
  // MERGE that only fills) leaves the shipped order untouched: the
  // IO-04 `_revalidateText` of the caller is the candidate check,
  // exactly as it was before the fill policy reached the candidate.
  final failure = unknownNodes == ImportUnknownNodes.reject
      ? null
      : _candidatePolicyFailure(
          registration: registration,
          limits: limits,
          tree: tree,
          relaxUndeclared: unknownNodes == ImportUnknownNodes.keep,
        );
  return (
    tree: tree,
    text: text,
    failure: failure,
    dropped: dropped,
    kept: kept,
    filledFromHost: filledFromHost,
    filledFromDefault: filledFromDefault,
  );
}

/// The `fillMissing` policy of a MERGED import: the host entries and the
/// declared-default pass planned against the post-drop MERGED CANDIDATE
/// [tree], and then materialized into it.
///
/// [Json5Document.applyAdd] is what the `replaceDocument`
/// stage uses; a merged candidate has no source to preserve — its text is
/// `_encodeStoredTree`'s own rendering — so the fill writes the value into
/// the candidate TREE and the text is re-rendered from it. That is the same
/// mechanism the merge itself uses, so the bytes land the way a merged
/// import always lands them.
///
/// The creation-only rule (F-P2-01) is enforced twice: the plan refuses a
/// target the candidate already holds, and [_treeWithCreation] refuses to
/// overwrite a key it finds present.
({
  Object? tree,
  String? encoded,
  List<String> fromHost,
  List<String> fromDefault,
  AisetFailure? failure,
}) _mergeCandidateFill({
  required AisetDocumentRegistration registration,
  required Map<String, String> host,
  required Principal principal,
  required Object? tree,
}) {
  final checks =
      _ImportFillChecks(descriptor: registration.descriptor, principal: principal);
  final refusal = checks.plan(host: host, tree: tree, stage: 'the merged candidate');
  if (refusal != null) {
    return (
      tree: tree, encoded: null, fromHost: const [], fromDefault: const [], failure: refusal
    );
  }
  var candidate = tree;
  for (final fill in checks.writes) {
    final Object? value;
    try {
      // The plan already refused a value text that does not parse.
      value = Json5Document(fill.valueText, origin: '<fill>').storedValue();
    } on Json5SourceException catch (error) {
      return (
        tree: tree,
        encoded: null,
        fromHost: const [],
        fromDefault: const [],
        failure: AisetFailure(
          AisetErrorCode.internalError,
          'The fill policy could not read the value it planned to write',
          detail: 'Path \'${fill.pointer}\'',
          issues: [AisetIssue(rule: 'import_policy', path: fill.pointer, message: error.message)],
        )
      );
    }
    final written = _treeWithCreation(candidate, _policyPointerTokens(fill.pointer), value);
    if (written.failure != null) {
      return (
        tree: tree,
        encoded: null,
        fromHost: const [],
        fromDefault: const [],
        failure: written.failure
      );
    }
    candidate = written.tree;
  }
  final String encoded;
  try {
    encoded = _encodeStoredTree(candidate);
  } on AisetFailure catch (error) {
    // A host value with no stored form (a non-finite
    // number is the one this grammar has). The candidate
    // cannot be rendered, so the import refuses with the
    // encoder's own answer as a VALUE — a fill must
    // never turn a caller error into a thrown
    // exception out of the pipeline.
    return (
      tree: tree,
      encoded: null,
      fromHost: const [],
      fromDefault: const [],
      failure: error
    );
  }
  return (
    tree: candidate,
    encoded: encoded,
    fromHost: checks.fromHost,
    fromDefault: checks.fromDefault,
    failure: null
  );
}

/// The tree [tree] with [value] created as a new object member at
/// [tokens], copying the containers along the path so the caller's
/// tree is never mutated.
///
/// A creation-only write, F-P2-01: a key that is already present, a parent
/// that is not an object and a missing parent are all refusals with
/// [AisetErrorCode.internalError] — never a silent overwrite and never a
/// silent no-op. The plan that produced the write rules each of them
/// out against this very tree, so reaching one here means plan
/// and tree disagree and the honest answer is a refusal that stores
/// nothing.
({Object? tree, AisetFailure? failure}) _treeWithCreation(
  Object? tree,
  List<String>? tokens,
  Object? value,
) {
  AisetFailure? failure;
  void refuse(String why) => failure ??= AisetFailure(
        AisetErrorCode.internalError,
        'The fill policy could not create the node it planned to write',
        detail: 'Path \'${pointerOfTokens(tokens!)}\'',
        issues: [
          AisetIssue(rule: 'import_policy', path: pointerOfTokens(tokens), message: why)
        ],
      );

  if (tokens == null || tokens.isEmpty) {
    // A pointer the policy stage cannot produce: it
    // refused the root and the append marker up front.
    refuse('the pointer addresses no node');
    return (tree: null, failure: failure);
  }

  Object? insert(Object? node, int depth) {
    final token = tokens[depth];
    if (!isObjectValue(node)) {
      refuse('its parent object is not in the candidate');
      return node;
    }
    final map = node! as Map<Object?, Object?>;
    final last = depth == tokens.length - 1;
    if (last) {
      if (mapHas(map, token)) {
        refuse('the node already has a value');
        return node;
      }
      return <String, Object?>{
        for (final entry in map.entries)
          if (entry.key is String) entry.key! as String: entry.value,
        token: value,
      };
    }
    if (!mapHas(map, token)) {
      refuse('its parent object is not in the candidate');
      return node;
    }
    final child = insert(mapValue(map, token), depth + 1);
    if (failure != null) return node;
    return <String, Object?>{
      for (final entry in map.entries)
        if (entry.key is String)
          entry.key! as String: entry.key == token ? child : entry.value,
    };
  }

  final result = insert(tree, 0);
  if (failure != null) return (tree: null, failure: failure);
  return (tree: result, failure: null);
}

/// Why the merged drop may not remove the subtrees at [roots], or
/// `null` when every position is the caller's to remove.
///
/// The question is asked of the STORED document, because that is where
/// the value being destroyed lives: a stored position
/// under a `read_only` or `secret` ancestor, or with a declared
/// `const`, is protected whatever key it was written under, so
/// an undeclared drift key inside such a subtree is
/// governed by it ([_governingNode], the one
/// resolution every SEC-01 and §12 surface uses). A
/// position nothing governs is the plain drift case an
/// ordinary `drop_unknown` repair removes too, and is the
/// caller's to clean.
///
/// Answers are pointer-only (SEC-01) and the codes are the established
/// family: `FORBIDDEN` for `read_only`/`const`,
/// `SECRET_ACCESS_DENIED` for a secret without `editSecret`.
AisetFailure? _mergedDropBoundaryFailure({
  required CompiledDescriptor descriptor,
  required Object? storedTree,
  required List<List<String>> roots,
  required Principal principal,
}) {
  for (final tokens in roots) {
    final pointer = pointerOfTokens(tokens);
    if (!_policyHoldsValue(storedTree, tokens)) continue; // the incoming side only
    DescriptorNode? governing(String p) =>
        descriptor.nodeAt(p) ?? (p.isEmpty ? null : descriptor.nodeAt(parentPointerText(p)));
    final node = governing(pointer) ??
        (tokens.isEmpty
            ? null
            : governing(pointerOfTokens(tokens.sublist(0, tokens.length - 1))));
    if (node == null) continue;
    if (node.readOnly) {
      return AisetFailure(
        AisetErrorCode.forbidden,
        'The drop policy would remove a read-only path and §12 checks the '
            'read_only boundary on import',
        detail: 'Path \'$pointer\' is read-only',
      );
    }
    // `const` needs no branch here: a const declaration fixes the
    // WHOLE subtree to its declared value, so removing a key
    // from it makes the candidate violate the `const` rule that the strict
    // candidate check below enforces, and the replacement's const
    // DELETION gate catches the omission case directly.
    if (node.secret && !principal.has(AisetPermission.editSecret)) {
      // SEC-01: the answer truncates at the OUTERMOST secret-governed
      // position and never names the drift key inside the subtree.
      // A principal without `editSecret` does not get to learn that a
      // key of that name exists there, and this same failure object
      // travels into the audit record and into
      // [AisetImportResult.toMap]. The shipped Import secret gate
      // truncates the same way (`_firstSecretWrite` and
      // `_firstSecretDeletion` stop at the outermost secret), so the two
      // answers of one boundary cannot disclose different amounts. A
      // `read_only` refusal keeps the precise pointer:
      // a read-only key name carries no confidentiality claim.
      final secretPointer = _outermostSecretAncestorOf(pointer, governing) ?? pointer;
      return AisetFailure(
        AisetErrorCode.secretAccessDenied,
        'The drop policy would remove a secret subtree and the principal lacks '
            'the ${AisetPermission.editSecret} permission',
        detail: 'Path \'$secretPointer\' is a secret subtree',
      );
    }
  }
  return null;
}

/// The outermost position at or above [pointer] that the descriptor governs
/// as `secret`, or `null` when nothing at or above it is secret.
///
/// This is the disclosure truncation the shipped Import secret
/// gates apply (`_firstSecretWrite` and `_firstSecretDeletion`
/// stop at the outermost secret and name nothing below it): a refusal
/// that a principal without `editSecret` can see may name the secret
/// subtree, never a key inside it.
///
/// The ancestor chain is asked through the same
/// [_governingNode]-shaped [governingNode] resolution every other SEC-01
/// surface uses, so an undeclared key below a secret subtree is answered by
/// that subtree and cannot be secret to one surface and open to another.
String? _outermostSecretAncestorOf(String pointer, _SecretGovernance governingNode) {
  for (final prefix in pointerPrefixes(pointer)) {
    if (governingNode(prefix)?.secret ?? false) return prefix;
  }
  return null;
}

/// The candidate check of the whole-document Import, with the issues the
/// applied policy deliberately accepts removed from the failure set.
///
/// [relaxUndeclared] is the [ImportUnknownNodes.keep] policy: ONLY the two
/// undeclared-key rules leave the failure set. Every other rule still
/// refuses — a type, range, required, const, enum, pattern, limit or resolution
/// error stops the import exactly as it does today.
///
/// The relaxation runs ONLY when the keep policy is in effect, and the caller
/// passes it to the pre-commit candidate check and to the identical recheck
/// inside [_commit]: a kept undeclared key is a property of THIS reviewed
/// import, not of the document, so a later ordinary
/// [AisetService.applyOperations] commit refuses on the same key
/// until it is dropped or declared — the state an externally edited file
/// already produces.
AisetFailure? _candidatePolicyFailure({
  required AisetDocumentRegistration registration,
  required Limits limits,
  required Object? tree,
  required bool relaxUndeclared,
}) {
  final errors = <AisetIssue>[];
  for (final issue in _resolveAndValidate(tree, registration, limits)) {
    if (issue.severity != AisetSeverity.error) continue;
    if (relaxUndeclared && _isUndeclaredIssue(issue)) continue;
    errors.add(issue);
  }
  if (errors.isEmpty) return null;
  return AisetFailure(
    AisetErrorCode.validationError,
    'Candidate configuration is invalid',
    issues: errors,
  );
}

/// Whether every error issue of the incoming validation is one the caller's
/// policy is defined to act on, so the incoming-source refusal waits for the
/// policy instead of ending the call.
///
/// * an `undeclared_field`/`undeclared_path` issue is covered by
///   [ImportUnknownNodes.drop] and [ImportUnknownNodes.keep];
/// * a `required` issue is covered by a fill map, which can supply the missing
///   node either directly or through its declared default.
///
/// Anything else — a type error, a range error, a `const` clash, a parse error,
/// a resource limit — is not a policy question and refuses with the shipped
/// answer. The waiver only lets the call REACH the policy: the strict CANDIDATE
/// check that follows is what accepts the result, so a policy that cannot
/// actually repair the document ends in that refusal rather than in a stored
/// document.
bool _incomingErrorsArePolicyCovered(
  List<AisetIssue> issues, {
  required ImportUnknownNodes unknownNodes,
  required Map<String, String>? fillMissing,
}) {
  if (unknownNodes == ImportUnknownNodes.reject && fillMissing == null) return false;
  final handlesUndeclared = unknownNodes != ImportUnknownNodes.reject;
  for (final issue in issues) {
    if (issue.severity != AisetSeverity.error) continue;
    if (handlesUndeclared && _isUndeclaredIssue(issue)) continue;
    if (fillMissing != null && issue.rule == 'required') continue;
    return false;
  }
  return true;
}

// -- the policy's shared helpers ---------------------------------------------

/// The pointer tokens of [pointer], or `null` when the JSON Pointer grammar
/// cannot read it, or it addresses no document node (the root, or the array
/// append marker).
List<String>? _policyPointerTokens(String pointer) {
  try {
    final tokens = parsePointer(pointer);
    if (tokens.isEmpty) return null;
    if (tokens.last == appendMarker) return null;
    return tokens;
  } on Json5PathException {
    return null;
  }
}

bool _samePolicyTokens(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// Whether [tokens] is at or below [prefix].
bool _policyDescends(List<String> tokens, List<String> prefix) {
  if (prefix.length > tokens.length) return false;
  for (var i = 0; i < prefix.length; i++) {
    if (tokens[i] != prefix[i]) return false;
  }
  return true;
}

/// Whether every token of [tokens] is an object key, i.e. whether the position
/// is a creatable declared node rather than an array index.
bool _policyAllKeyTokens(List<String> tokens) =>
    tokens.every((token) => indexValue(token) == null);

/// The value at [tokens] in the stored tree [tree], plus the fact that the path
/// resolved. An explicit `null` counts as a value: absent and null are distinct
/// states (SPEC.md amendment 2) and a deliberate null is not something a fill
/// silently overwrites.
(Object? value, bool has)? _policyLookup(Object? tree, List<String> tokens) {
  Object? current = tree;
  for (final token in tokens) {
    if (isObjectValue(current)) {
      final map = current! as Map<Object?, Object?>;
      if (!mapHas(map, token)) return null;
      current = map[token];
    } else if (isArrayValue(current)) {
      final index = indexValue(token);
      final items = current! as List<Object?>;
      if (index == null || index >= items.length) return null;
      current = items[index];
    } else {
      return null;
    }
  }
  return (current, true);
}

/// Whether the stored tree [tree] holds a value at [tokens].
bool _policyHoldsValue(Object? tree, List<String> tokens) =>
    _policyLookup(tree, tokens) != null;

/// The value at [tokens] in the stored tree [tree], or `null` when the path does
/// not resolve.
Object? _policyValueAt(Object? tree, List<String> tokens) => _policyLookup(tree, tokens)?.$1;

/// Every pointer of the subtrees under [roots] that [tree] holds, the root of
/// each subtree included, sorted.
///
/// Pointers are built from the DECODED keys — the same construction the
/// validator uses — so a reported pointer is identical to the one an ordinary
/// commit later refuses on.
List<String> _subtreePointers(Object? tree, List<List<String>> roots) {
  final out = <String>[];
  void collect(Object? value, List<String> path) {
    out.add(pointerOfTokens(path));
    if (isObjectValue(value)) {
      final map = value! as Map<Object?, Object?>;
      for (final entry in map.entries) {
        final key = entry.key;
        if (key is! String) continue;
        collect(entry.value, [...path, key]);
      }
    } else if (isArrayValue(value)) {
      final items = value! as List<Object?>;
      for (var i = 0; i < items.length; i++) {
        collect(items[i], [...path, '$i']);
      }
    }
  }

  void walk(Object? value, List<String> path) {
    if (isObjectValue(value)) {
      final map = value! as Map<Object?, Object?>;
      for (final entry in map.entries) {
        final key = entry.key;
        if (key is! String) continue;
        final child = [...path, key];
        if (roots.any((root) => _samePolicyTokens(root, child))) {
          collect(entry.value, child);
          continue;
        }
        walk(entry.value, child);
      }
      return;
    }
    if (isArrayValue(value)) {
      final items = value! as List<Object?>;
      for (var i = 0; i < items.length; i++) {
        walk(items[i], [...path, '$i']);
      }
    }
  }

  walk(tree, const []);
  out.sort();
  return out;
}

/// The declared default [value] as JSON5 value text, or `null` when it has no
/// stored form (a placeholder, a non-finite number, a value this grammar cannot
/// write). Such a node is not materialized and simply stays absent, which
/// the candidate check then answers the way it always did.
String? _defaultAsValueText(Object? value) {
  if (value == null) return 'null';
  if (value is bool) return value ? 'true' : 'false';
  if (value is int) return '$value';
  if (value is BigInt) return '$value';
  if (value is double) {
    if (!value.isFinite) return null;
    return value == value.roundToDouble() && value.abs() < 1e15
        ? value.toInt().toString()
        : '$value';
  }
  if (value is String) return _encodeJson5String(value);
  if (isObjectValue(value)) {
    final map = value as Map<Object?, Object?>;
    final parts = <String>[];
    for (final entry in map.entries) {
      final key = entry.key;
      if (key is! String) return null;
      final inner = _defaultAsValueText(entry.value);
      if (inner == null) return null;
      parts.add('${_encodeJson5Key(key)}: $inner');
    }
    return '{${parts.join(', ')}}';
  }
  if (isArrayValue(value)) {
    final items = value as List<Object?>;
    final parts = <String>[];
    for (final item in items) {
      final inner = _defaultAsValueText(item);
      if (inner == null) return null;
      parts.add(inner);
    }
    return '[${parts.join(', ')}]';
  }
  return null;
}

/// The candidate tree [tree] with every undeclared subtree named by [roots]
/// removed; the merged-candidate half of the [ImportUnknownNodes.drop] policy.
///
/// The stored-side removal is guarded by
/// [_mergedDropBoundaryFailure] before this runs, so no protected
/// position is ever removed here.
Object? _filterUndeclaredTrees(Object? tree, List<List<String>> roots) {
  Object? walk(Object? value, List<String> path) {
    if (isObjectValue(value)) {
      final map = value! as Map<Object?, Object?>;
      final kept = <String, Object?>{};
      for (final entry in map.entries) {
        final key = entry.key;
        if (key is! String) continue;
        final child = [...path, key];
        if (roots.any((root) => _samePolicyTokens(root, child))) continue;
        kept[key] = walk(entry.value, child);
      }
      return kept;
    }
    if (isArrayValue(value)) {
      final items = value! as List<Object?>;
      return [for (var i = 0; i < items.length; i++) walk(items[i], [...path, '$i'])];
    }
    return value;
  }

  return walk(tree, const []);
}

/// The OUTERMOST undeclared pointer paths of a candidate issue list, in
/// canonical form and deduplicated.
///
/// This is the set the drop policy removes and the set the keep policy reports.
/// The validator names the outermost undeclared key and does not descend the
/// subtree, so an undeclared subtree is one entry.
List<List<String>> _undeclaredRootsOf(List<AisetIssue> issues) {
  final found = <List<String>>[];
  for (final issue in issues) {
    if (!_isUndeclaredIssue(issue)) continue;
    final tokens = _policyPointerTokens(issue.path);
    if (tokens == null) continue;
    if (found.any((kept) => _samePolicyTokens(kept, tokens))) continue;
    found.add(tokens);
  }
  final outermost = <List<String>>[];
  final sorted = [...found]..sort((a, b) => a.length.compareTo(b.length));
  for (final tokens in sorted) {
    if (outermost.any((kept) => _policyDescends(tokens, kept))) continue;
    outermost.add(tokens);
  }
  return outermost;
}

/// The top-level change-path pointer of [pointer]: `/legacy` for
/// `/legacy` and for `/legacy/deep`, and `pointer` itself
/// when it is already top-level.
String _topLevelPointerOf(String pointer) {
  final cut = pointer.indexOf('/', 1);
  return cut < 0 ? pointer : pointer.substring(0, cut);
}

/// Whether [issue] is one of the two undeclared-key rules, at error severity.
bool _isUndeclaredIssue(AisetIssue issue) =>
    issue.severity == AisetSeverity.error &&
    (issue.rule == 'undeclared_field' || issue.rule == 'undeclared_path');
