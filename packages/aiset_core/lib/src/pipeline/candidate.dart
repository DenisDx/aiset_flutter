part of 'pipeline.dart';

/// The mandatory stage order of one write (`SPEC.md` amendment 8, normative):
///
/// ```text
/// authorize → revisions → candidate → resolve → validate → preserve
///           → probe → recheck → commit → apply → audit
/// ```
///
/// The enum documents the order in code; the steps themselves are the private
/// work of [AisetService]. A dry run stops after **preserve** — the
/// preservation check the candidate stage performs on the way is part of
/// producing the candidate — and never reaches probe, recheck, commit, apply
/// or audit, so no callback, subscription or notification can observe a
/// candidate that was not stored.
enum PipelineStage {
  /// The actor is identified and the operation's permission is held; a
  /// subtree the actor may not read or edit is refused here.
  authorize('authorize'),

  /// The revision pair is complete and current.
  revisions('revisions'),

  /// The staged operations are applied to one candidate source sequentially,
  /// so a later one sees an earlier one.
  candidate('candidate'),

  /// The candidate is resolved through the descriptor.
  resolve('resolve'),

  /// The resolved candidate is validated: the resource limits and then the
  /// descriptor constraints.
  validate('validate'),

  /// The candidate keeps every comment of the source it edited; an unsafe
  /// splice is refused rather than a reserialization.
  preserve('preserve'),

  /// The host's pre-commit probes may veto.
  probe('probe'),

  /// The snapshot is re-read and re-checked, so a long probe cannot let a
  /// stale candidate win.
  recheck('recheck'),

  /// The candidate is written once, conditionally.
  commit('commit'),

  /// The application handler runs for a `live`/`reload` change.
  apply('apply'),

  /// The audit record and the subscriptions.
  audit('audit');

  const PipelineStage(this.label);

  /// The name recorded in a diagnostic.
  final String label;
}

/// The outcome of the candidate / resolve / validate / preserve run for one
/// batch.
///
/// Exactly one of these shapes results:
///
/// * a usable [candidateText] with no [hasErrors] — the pipeline may commit;
/// * a [candidateText] carrying error issues, which refuses the batch with
///   `VALIDATION_ERROR`;
/// * no candidate at all, because an operation was refused
///   ([vetoedOperation] names its 0-based position) or because a comment
///   would have been lost ([preservationConflict] names the pointer).
final class CandidateOutcome {
  CandidateOutcome._({
    this.candidateText,
    this.candidateDocument,
    required this.issues,
    this.preservationConflict,
    this.vetoedOperation,
    this.failure,
  });

  /// The candidate source text, or `null` when the run produced none.
  final String? candidateText;

  /// The candidate as a parsed document.
  final Json5Document? candidateDocument;

  /// Every structured issue the stages found.
  final AisetIssueList issues;

  /// The pointer whose replacement could not keep its comments attached.
  final String? preservationConflict;

  /// The 0-based index of the operation that was refused, when one was.
  final int? vetoedOperation;

  /// The permission denial that stopped the batch, when one
  /// happened. A denied actor is the answer of the whole
  /// call, and it is reported as a value rather than an
  /// exception so that a transport can render the same envelope a
  /// rejected candidate gets (`SPEC.md` amendments 8, 9 and 14).
  final AisetFailure? failure;

  /// Whether an error-severity issue blocks the candidate.
  bool get hasErrors => issues.hasErrors;

  /// Whether a comment had to be dropped to produce the candidate.
  bool get hasPreservationConflict => preservationConflict != null;

  @override
  String toString() =>
      'CandidateOutcome(${candidateText == null ? 'no candidate' : 'candidate'}, '
      '${issues.items.length} issues)';
}

/// Applies [operations] in sequence to [text], then resolves, validates and
/// preservation-checks the result.
///
/// Each operation is authorized against the descriptor and the principal
/// before it is applied, and the next operation sees the previous one's
/// result, which is what makes create-the-container-then-fill-it work inside a
/// single batch (`SPEC.md` amendment 8).
///
/// A refused operation stops the batch and no candidate is kept: the whole
/// batch is saved by one write or not at all. Nothing here rolls back an
/// external action, and this is not a distributed transaction.
CandidateOutcome buildCandidate({
  required String text,
  required List<AisetOperation> operations,
  required AisetDocumentRegistration registration,
  required Principal principal,
  required Limits limits,
}) {
  // The engine's own backstop of the A-P6 invariant
  // (`spec_aiset_extensions.md`: an opaque body is never parsed or
  // validated). `AisetService._reload` refuses an opaque registration on
  // every surface it owns, but this function is PUBLIC
  // (`aiset_core.dart`) and a host or a future engine caller can reach
  // it with a registration the service never saw; this line is what
  // makes "opaque bytes are never parsed" a property of the engine and
  // not of one class. The refusal precedes the base parse.
  if (registration.opaque) _refuseOpaqueRegistration(registration);
  final issues = AisetIssueList();
  final base = Json5Document(text, origin: registration.documentId);
  var current = text;
  for (var position = 0; position < operations.length; position++) {
    final operation = operations[position];
    try {
      current = _applyAuthorized(current, operation, registration, principal);
      // D-3 (`SPEC_.md` "adopted engine semantics"): exceeding the
      // structural depth limit is a PRE-WRITE veto on the operation, not
      // a post-splice `max_depth` issue at the deep path. The check runs on
      // the candidate this operation produced, so the batch is
      // refused before anything is reported or committed; the whole-document
      // `max_depth` rule of the validator stays for every other route.
      _refuseOverDeepCandidate(current, operation, limits);
    } on AisetVeto catch (veto) {
      if (veto.preservationConflict) {
        return CandidateOutcome._(
            issues: issues, preservationConflict: operation.checkedPath);
      }
      issues.of(
        'operation',
        operation.path,
        'Operation ${position + 1} (${operation.kind.label}) failed: ${veto.message}',
      );
      return CandidateOutcome._(issues: issues, vetoedOperation: position);
    } on AisetFailure catch (denied) {
      return CandidateOutcome._(issues: issues, vetoedOperation: position, failure: denied);
    }
  }

  // Every operation applied. The candidate is parsed, resolved and
  // validated as a whole, so an edit that is legal operation by operation and
  // illegal as a document is still refused.
  final Json5Document candidate;
  try {
    candidate = Json5Document(current, origin: registration.documentId);
  } on Json5SourceException catch (error) {
    issues.of('parse', '', error.message);
    return CandidateOutcome._(issues: issues);
  }
  final stored = candidate.storedValue();
  final structural = [for (final i in checkLimits(stored, limits: limits)) _asIssue(i)];
  if (structural.isNotEmpty) {
    issues.addAll(structural);
    return CandidateOutcome._(
        candidateText: current, candidateDocument: candidate, issues: issues);
  }
  issues.addAll(_resolveAndValidate(stored, registration, limits));
  // Every reported rule points at the text the caller would have to
  // edit, so a UI can jump to the line
  // (`SPEC.md` amendment 26: a structured issue contains path, rule or
  // code, severity, message and source location where available).
  issues.locateWith((path) => locatePointer(candidate, path));
  // The preservation stage: the candidate keeps every comment of the
  // source that the batch did not legitimately address.
  final touched = touchedPaths(base, candidate, operations);
  if (!commentsPreserved(source: base, candidate: candidate, touched: touched)) {
    return CandidateOutcome._(
      candidateText: current,
      candidateDocument: candidate,
      issues: issues,
      preservationConflict: touched.isEmpty ? '' : touched.first,
    );
  }
  return CandidateOutcome._(
      candidateText: current, candidateDocument: candidate, issues: issues);
}

/// The `origin` label the source seam gives its documents when the host names
/// no document id. A plain label, never a path: `SPEC.md`
/// amendment 4 keeps paths out of user-facing identifiers, and this is the
/// seam's ONLY use of an id.
const String kSourceSeamOrigin = '<source>';

// -- the string-based source seam (A-P1) ------------------------------------
//
// Validate or edit a JSON5 source the host holds as TEXT, with no storage and
// no registration. A host that owns persistence keeps exactly four things —
// descriptor text, source text, operations, principal — and `editSource` and
// `validateSource` take just those, running the SAME candidate engine a
// registered document runs.
//
// They live in this file because it is `part of 'pipeline.dart'`: the seam
// reaches `_resolveAndValidate` and the private `CandidateOutcome` constructor,
// which a separate file could not, and the alternative would be a SECOND
// implementation of the pipeline — the failure mode this phase exists to avoid.
// Both are purely additive: no registered path changed behavior.
//
// What the seam does NOT do, deliberately:
//
// * it touches no storage. Both build their registration over
//   `_SourceSeamStorage`, whose every operation throws, so a seam call cannot
//   read, write, or fake a revision, and cannot reach `AisetService`'s
//   `_states`, `_reload` or `registrationOf`;
// * it redacts nothing. The candidate text is the UN-PROJECTED engine output:
//   `applyOperations` reports a secret-projected candidate to a principal that
//   may not read secrets, and the seam has no such view. A host that shows a
//   seam result to a client must project it first with the existing view
//   helpers — a seam result is NOT client-safe;
// * it persists nothing and reports no revision, changed paths, application
//   state or audit record: the host owns those, which is the A-P1 contract.
//
// A malformed descriptor text throws `DescriptorException`
// (`INVALID_DESCRIPTOR`), exactly as `AisetService.register` does, because both
// construct the same `AisetDocumentRegistration`.
//
// Cost: a registration compiles its descriptor, so each seam call compiles it
// again. Measured on a release build of this suite: at
// 120 descriptor keys one `validateSource` call is about 9 ms of which the
// `compileDescriptor` part is about 2.3 ms; at 600 keys the whole call is about
// 10.5 ms with the compile part about 8.1 ms, i.e. the per-call compile
// dominates as the descriptor grows. A
// compiled-descriptor overload (accepting a `CompiledDescriptor` so a host
// that validates repeatedly against one descriptor pays once) is deliberately
// OUT of A-P1: it is a new public surface and a separate decision.

/// One edit of a source TEXT, through the registered candidate engine, with no
/// storage and no registration (`spec_aiset_extensions.md` A-P1).
///
/// Returns [buildCandidate]'s outcome UNCHANGED — same
/// `candidateText`, `issues`, `preservationConflict`, `vetoedOperation` and
/// `failure` a registered dry run produces for the same inputs — because a
/// second result type would only duplicate its six fields.
///
/// Security: the candidate text is the UN-PROJECTED engine
/// output. A `secret` value the batch did not address appears in it
/// VERBATIM, even for a principal that lacks `read_secret` — unlike
/// `AisetService.applyOperations`, which projects its candidate through
/// `_candidateForPrincipal`. This result is therefore NOT client-safe; a host
/// that presents it to a client must apply its own redaction first. (The
/// registered read path takes the opposite posture and REFUSES
/// an inaccessible raw source — `AisetSnapshot.rawSourceVisible`
/// answers `SECRET_ACCESS_DENIED` — but reproducing that refusal here would be
/// a behavior change and a projection capability is out of A-P1 scope, so the
/// seam only warns.)
///
/// [documentId] labels PARSE failures — it is the `Json5Document` `origin`,
/// so `Json5ParseException.toString()` ends with "in" and that
/// label — and the parsed document's own `origin`. No `AisetIssue`
/// message carries it. It addresses nothing, because there is nothing to
/// address.
///
/// Authorization, stated exactly:
///
/// * the seam's OWN gate is `AisetPermission.validate`,
///   checked up front and returned as `failure` — the identical gate
///   `AisetService.applyOperations` applies to a dry run (and the
///   same refusal shape: a value, never an exception). The seam
///   requires NOT `AisetPermission.write` because it writes nothing: it cannot
///   store, so demanding the write right would gate a pure
///   computation on a permission whose subject the caller never touches.
///   A host that then PERSISTS the returned text performs that
///   write under its own authority, outside this library;
/// * everything else is INHERITED, not re-implemented: the per-operation
///   `secret`/`read_only`/`const`/fixed-children/fixed-child rungs and the
///   secret batch redaction of `authorization.dart`, the D-3 pre-write
///   depth veto, the resolve/validate stages and the comment-preservation
///   refusal. This function adds no rule of its own beyond the gate above.
///
/// Reading a refusal: a `failure` with a NULL
/// [CandidateOutcome.vetoedOperation] is the seam's OWN `validate` gate
/// (measured: `FORBIDDEN`, `vetoedOperation: null`); a non-null
/// [CandidateOutcome.vetoedOperation] names the 0-based operation an
/// INHERITED per-operation rung refused (measured: a `read_only` write is
/// `FORBIDDEN` with `vetoedOperation: 0`).
///
/// Not to be confused with its sibling, deliberately
/// asymmetric in HOW the same gate is reported: [editSource] returns the
/// refusal as a `failure` VALUE, mirroring `AisetService.applyOperations`
/// (`_refused`), while [validateSource] THROWS it, mirroring
/// `AisetService.validateDocumentSource` (`_require`). Each entry point copies
/// the shape of the service surface it stands in for.
///
/// An unparseable [source] THROWS `Json5ParseException`, like
/// [buildCandidate] it delegates to; a source that parses but is
/// invalid comes back as error issues instead. [validateSource] is the entry
/// point that reports a parse refusal as a `parse` issue.
///
/// Scope: these seam entries are for TEXT JSON5 documents a
/// host intends to parse — the opaque placeholder descriptor
/// [kOpaquePlaceholderDescriptor] is not a "works-with-anything"
/// descriptor, and validating an opaque or vault body through the
/// seam proves nothing about it (`spec_aiset_extensions.md`
/// A-P6: opaque bytes are never validated). Read and write
/// an opaque document through `AisetService.readOpaque` and
/// `writeOpaque` over an `opaque: true` registration instead.
CandidateOutcome editSource({
  required String descriptorSource,
  required String source,
  required List<AisetOperation> operations,
  required Principal principal,
  List<String> typedefSources = const [],
  List<DescriptorFragment> fragments = const [],
  List<MountLayer> layers = const [],
  Resolver resolver = const Resolver(),
  Limits limits = Limits.defaultProfile,
  String documentId = kSourceSeamOrigin,
}) {
  final gate = _sourceSeamPermission(principal);
  if (gate != null) {
    // The same shape a registered dry run returns for a denied
    // actor: no candidate, the denial as the answer of the whole call.
    return CandidateOutcome._(issues: AisetIssueList(), failure: gate);
  }
  final registration = _sourceSeamRegistration(
    descriptorSource: descriptorSource,
    typedefSources: typedefSources,
    fragments: fragments,
    layers: layers,
    resolver: resolver,
    documentId: documentId,
  );
  return buildCandidate(
    text: source,
    operations: operations,
    registration: registration,
    principal: principal,
    limits: limits,
  );
}

/// The descriptor and validation half of the seam: the issues a
/// host's source TEXT would get against [descriptorSource], with no operations,
/// no storage and no registration (`spec_aiset_extensions.md` A-P1).
///
/// Same engine as the registered pipeline: [applyMountLayers] →
/// `buildEffective` → the constraint walk (`_resolveAndValidate`, the very
/// function `buildCandidate` calls). This is therefore the SAME
/// descriptor/validation walk as `AisetService.validateDocumentSource`
/// (that method's own line is the same `_resolveAndValidate`
/// call), and pinned to agree with it on the case below.
/// Limits default to [Limits.defaultProfile], the service's own default.
///
/// Known difference from [editSource], inherited and NOT a seam
/// bug: `buildCandidate` (which [editSource] delegates to) applies one
/// EXTRA pre-resolution `checkLimits` pass over the
/// STORED tree and short-circuits on any hit, whereas
/// `_resolveAndValidate` resolves first and returns the resolution
/// errors before the constraint walk. So when one source has BOTH a
/// stored-tree limit breach AND a resolution error, the two seam
/// entries report DIFFERENT rules — measured, with
/// `Limits(maxStringLength: 8)` and a `string` node whose `env`
/// is `allowed: false`, on a source whose `e` is an env placeholder
/// and whose `n` is a ten-rune string:
/// [editSource] reports `max_string_length@/n` and
/// [validateSource] reports `env_not_allowed@/e` (which is also what
/// `validateDocumentSource` reports). The registered surface
/// disagrees the same way (`applyOperations(dryRun: true)` vs
/// `validateDocumentSource`), so neither entry point is wrong; a host that
/// needs BOTH answers calls both. Note a stored `TemplateRef` is not
/// measured by `checkLimits`, so a placeholder is not itself a
/// stored-limit case.
///
/// Not to be confused with `AisetService.validateDocumentSource`,
/// which this mirrors in shape but is NOT: that method needs a
/// REGISTERED document (`registrationOf`), reads the stored revision, and
/// returns an `AisetValidationResult`; [validateSource]
/// needs neither a registration nor storage and returns the bare
/// `AisetIssueList` so `hasErrors` is available.
///
/// A source this engine cannot PARSE returns ONE `parse` issue rather than
/// throwing — the shape `AisetService.validateDocumentSource` uses for an
/// external candidate, and what lets a host render "this text is not
/// valid yet" without catching a library exception. (This is the
/// deliberate opposite of [editSource], which throws,
/// because it delegates to `buildCandidate`.)
///
/// Authorization: `AisetPermission.validate`, the permission
/// `validateDocumentSource` requires, thrown as `AisetFailure`
/// (`FORBIDDEN`) exactly as that method's `_require` does. The seam has no
/// secret-projection view, so the issues it returns may QUOTE nothing but
/// can name a secret PATH; a caller that shows the
/// issue list to a client must apply the existing view helpers first.
///
/// Scope: this entry is for a TEXT JSON5 document a host intends to
/// parse — the opaque placeholder descriptor
/// [kOpaquePlaceholderDescriptor] is not a "works-with-anything"
/// descriptor, and validating an opaque or vault body through the
/// seam proves nothing about it (`spec_aiset_extensions.md`
/// A-P6: opaque bytes are never validated). Read and write an
/// opaque document through `AisetService.readOpaque` and
/// `writeOpaque` over an `opaque: true` registration instead.
AisetIssueList validateSource({
  required String descriptorSource,
  required String source,
  required Principal principal,
  List<String> typedefSources = const [],
  List<DescriptorFragment> fragments = const [],
  List<MountLayer> layers = const [],
  Resolver resolver = const Resolver(),
  Limits limits = Limits.defaultProfile,
  String documentId = kSourceSeamOrigin,
}) {
  final gate = _sourceSeamPermission(principal);
  if (gate != null) throw gate;
  final issues = AisetIssueList();
  final Json5Document candidate;
  try {
    candidate = Json5Document(source, origin: documentId);
  } on Json5SourceException catch (error) {
    // A refusal to READ the text is an issue, not an
    // exception: the caller asked what is wrong with it.
    issues.of('parse', '', error.message);
    return issues;
  }
  final registration = _sourceSeamRegistration(
    descriptorSource: descriptorSource,
    typedefSources: typedefSources,
    fragments: fragments,
    layers: layers,
    resolver: resolver,
    documentId: documentId,
  );
  issues.addAll(_resolveAndValidate(candidate.storedValue(), registration, limits));
  return issues;
}

/// The seam's single up-front gate: `AisetPermission.validate`, or
/// the refusal a caller who lacks it gets.
///
/// Both entry points run the SAME check because neither
/// stores anything: `editSource` mirrors a registered DRY RUN
/// (which the service gates on `validate`), and [validateSource]
/// mirrors `validateDocumentSource` (which requires `validate`
/// too). `AisetPermission.write` is deliberately NOT asked for — see
/// [editSource].
AisetFailure? _sourceSeamPermission(Principal principal) {
  if (principal.has(AisetPermission.validate)) return null;
  return AisetFailure(AisetErrorCode.forbidden,
      'Principal \'${principal.id}\' lacks ${AisetPermission.validate}');
}

/// The registration the seam runs over: [storage] is the
/// never-writable [_SourceSeamStorage], and the descriptor is
/// compiled on the same `compileDescriptor` path `AisetService.register` uses.
AisetDocumentRegistration _sourceSeamRegistration({
  required String descriptorSource,
  required List<String> typedefSources,
  required List<DescriptorFragment> fragments,
  required List<MountLayer> layers,
  required Resolver resolver,
  required String documentId,
}) =>
    AisetDocumentRegistration(
      documentId: documentId,
      storage: _SourceSeamStorage(),
      descriptorSource: descriptorSource,
      resolver: resolver,
      typedefSources: typedefSources,
      fragments: fragments,
      layers: layers,
    );

/// The adapter that makes a source-seam registration structurally
/// storage-free: every read and every write throws, so a seam path
/// can neither observe nor fake stored bytes.
///
/// It is PRIVATE and never exported: no caller can obtain it, and
/// `buildCandidate`/`applyOperations` never see it. Throwing rather than
/// returning a benign value is required: never silently simulate
/// success. An accidental reach into storage is a bug in the seam, and it
/// must fail loudly instead of reporting a plausible revision.
///
/// [capabilities] is the ONE member that does not throw, because
/// `AisetDocumentRegistration` construction may report the adapter's
/// declared mode. It declares the truth: nothing is persistent, no
/// conditional write exists, and no backend validates anything.
final class _SourceSeamStorage implements AisetStorage {
  static const String _refusal =
      'the string-based source seam has no storage (A-P1): a source-seam '
          'call must never read or write a stored document';

  @override
  AisetStorageCapabilities get capabilities => const AisetStorageCapabilities(
        mode: StorageMode.memory,
        persistent: false,
        conditionalWrite: false,
        crossContextConcurrency: false,
        // false, not true: this adapter can never store, so it has
        // no source-preservation to promise. Nothing in aiset_core reads this
        // flag as a gate (hosts re-export it, e.g. `aiset_remote`
        // and the bootstrap adapters), so this is a HONEST-DECLARATION
        // fix, not an enforcement change.
        sourcePreservation: false,
        backup: false,
        history: false,
        loadLkg: false,
        changeNotifications: false,
        validationAuthority: ValidationAuthority.none,
        note: 'source seam: no storage, writes throw',
      );

  @override
  Future<AisetStoredDocument> read() => Future.error(AisetFailure(
      AisetErrorCode.unsupportedCapability, 'read: $_refusal'));

  @override
  Future<AisetCommitResult> compareAndSwap({
    required String expectedRevision,
    required String sourceText,
  }) =>
      Future.error(AisetFailure(
          AisetErrorCode.unsupportedCapability, 'compareAndSwap: $_refusal'));

  @override
  Future<AisetCommitResult> createIfAbsent(String sourceText) => Future.error(
      AisetFailure(AisetErrorCode.unsupportedCapability, 'createIfAbsent: $_refusal'));
}

/// D-3 (`SPEC_.md` "Compatibility sync with aiset 0.1.1: adopted engine
/// semantics"): the write path refuses a candidate that exceeds the
/// structural depth limit BEFORE it is reported or committed, as an
/// `operation` veto on the operation's governed container — not as a
/// post-splice `max_depth` issue at the deep path.
///
/// The check runs once per staged operation, over the subtree that operation
/// inserted or rewrote: the batch loop turns the thrown [AisetVeto]
/// into `operation@<operation path>` plus `vetoedOperation`, so the whole batch
/// is refused and nothing is written (`SPEC.md` §12). Because only the
/// addressed subtree is re-walked, an operation that does not
/// deepen the document can never be blamed for depth it
/// did not introduce. The `max_depth` rule itself stays a validator rule for
/// whole-document checks — only the write-path reporting moves.
void _refuseOverDeepCandidate(
  String candidateText,
  AisetOperation operation,
  Limits limits,
) {
  final isSetOrAdd = operation.kind == AisetOperationKind.set ||
      operation.kind == AisetOperationKind.add;
  if (!isSetOrAdd) {
    return; // only these introduce a (deeper) value; move/rename cannot
  }
  final valueText = operation.valueText;
  if (valueText == null || valueText.trim().isEmpty) return; // reported elsewhere
  // Parse just the submitted value: its own nesting is all this
  // operation adds, so the whole candidate never needs a
  // second walk.
  final Object? value;
  try {
    value = Json5Document(valueText, origin: '<value>').storedValue();
  } on Json5SourceException {
    return; // a value that does not parse is reported by the ordinary stage
  }

  // `checkLimits` counts the document root at depth 0 and one more per level,
  // and reports at `depth > maxDepth`. The value this operation writes is
  // mounted at the address it names, so its own depth plus the number of
  // tokens in that pointer is the absolute depth the whole-
  // document walk would give the deepest new position.
  // (A `set` of `/obj` of `{a:{b:{c:"1"}}}` puts `"1"` at
  // depth 1 + 3 = 4; an `add` of `/list/-` mounts the item at
  // depth 2 because the append token is itself one level.)
  final mountDepth = parsePointer(operation.path, allowAppend: true).length;

  var deepest = mountDepth;
  void walk(Object? node, int depth) {
    if (depth > deepest) deepest = depth;
    if (node is Map<String, Object?>) {
      for (final item in node.values) {
        walk(item, depth + 1);
      }
    } else if (node is List<Object?>) {
      for (final item in node) {
        walk(item, depth + 1);
      }
    }
  }

  walk(value, mountDepth);
  if (deepest > limits.maxDepth) {
    throw AisetVeto(
        'Depth exceeds ${limits.maxDepth} at \'${operation.path}\'');
  }
}

/// The resolution and constraint walk over a candidate tree.
///
/// Resolution problems are issues of their own; the constraint walk runs only
/// when resolution produced no error, because a value that could not be
/// resolved has no type to check and every following complaint would be an
/// artefact of the first (`SPEC.md` amendments 6 and 8).
List<AisetIssue> _resolveAndValidate(
  Object? stored,
  AisetDocumentRegistration registration,
  Limits limits,
) {
  // The shared validation funnel: `buildCandidate`, the
  // service's `validateDocumentSource`/`_revalidateText` recheck and the
  // Import policy walks of `import_policies.dart` all reach the
  // descriptor through this line. `buildCandidate` refuses an opaque
  // registration at its own head; this is the
  // backstop for the routes that do not pass through it, so no
  // future caller can validate an opaque body against the
  // placeholder descriptor by accident.
  if (registration.opaque) _refuseOpaqueRegistration(registration);
  final out = <AisetIssue>[];
  final layered = applyMountLayers(stored, registration.layers);
  final resolution = buildEffective(
      layered.tree, registration.descriptor.root, registration.resolver);
  for (final issue in resolution.issues) {
    out.add(AisetIssue(
      rule: issue.rule,
      path: issue.path,
      message: issue.message,
      severity: issue.severity == ResolutionSeverity.error
          ? AisetSeverity.error
          : AisetSeverity.warning,
    ));
  }
  if (out.any((i) => i.severity == AisetSeverity.error)) return out;
  out.addAll(validateResolved(resolution.value, registration, limits));
  return out;
}

/// The constraint walk over a resolved tree, with the resource limits applied
/// first (`SPEC.md` amendment 26).
///
/// Guarded like [_resolveAndValidate]: this is the funnel
/// of the snapshot builder (views.dart), and it does not
/// pass through `_resolveAndValidate` — it is that
/// function's callee — so a public call of
/// [validateResolved] with an opaque registration would otherwise run
/// the placeholder walk. The opaque body has no
/// resolved tree to check (A-P6): refusal.
List<AisetIssue> validateResolved(
  Object? effective,
  AisetDocumentRegistration registration,
  Limits limits,
) {
  if (registration.opaque) _refuseOpaqueRegistration(registration);
  final structural = [for (final i in checkLimits(effective, limits: limits)) _asIssue(i)];
  if (structural.isNotEmpty) return structural;
  return [
    for (final issue
        in validateDocument(effective, registration.descriptor.root, limits: limits).issues)
      _asIssue(issue),
  ];
}

AisetIssue _asIssue(ValidationIssue issue) => AisetIssue(
      rule: issue.rule,
      path: issue.path,
      message: issue.message,
      severity:
          issue.severity == ValidationSeverity.error ? AisetSeverity.error : AisetSeverity.warning,
    );

/// The pointers the batch addressed, which decide which comments were
/// allowed to disappear.
///
/// Both the stored and the candidate document are walked, because a batch may
/// create a container and then fill it, and a `rename`
/// produces a pointer that exists only after the batch
/// (`SPEC.md` amendment 8).
List<String> touchedPaths(
    Json5Document base, Json5Document candidate, List<AisetOperation> operations) {
  final touched = <String>{};
  for (final operation in operations) {
    for (final document in [base, candidate]) {
      touched.addAll(pathsSafely(document, operation.checkedPath));
      final secondary = operation.secondaryPath;
      if (secondary != null) touched.addAll(pathsSafely(document, secondary));
    }
    if (operation.kind == AisetOperationKind.rename) {
      final parent = splitPointer(operation.path).parentPointer;
      final newKey = operation.to;
      if (newKey != null && newKey.isNotEmpty) {
        final pointer = '$parent/${escapeToken(newKey)}';
        touched.addAll(pathsSafely(base, pointer));
        touched.addAll(pathsSafely(candidate, pointer));
      }
    }
  }
  return touched.toList()..sort();
}

/// Whether the candidate keeps every comment of [source] that lies
/// outside the paths the batch addressed.
///
/// This is the observable half of the preservation stage. Nothing may
/// be lost: an untouched comment of the source must still appear in
/// the candidate, with the same kind and text. A comment may
/// legitimately be *re-owned* by the splice (removing an array item
/// renumbers its siblings), and a submitted
/// `value_text` may bring a new comment of its own, so the test is
/// inclusion of the untouched source comments, not set
/// equality. Whether a comment was *detached* from the value it belongs
/// to is refused earlier by the splice engine itself with
/// `COMMENT_PRESERVATION_CONFLICT` (`SPEC.md` amendment 3
/// write rules 1, 2 and 6).
bool commentsPreserved({
  required Json5Document source,
  required Json5Document candidate,
  required List<String> touched,
}) {
  final kept = <String, int>{};
  for (final comment in candidate.comments) {
    final key = _commentKey(comment);
    kept[key] = (kept[key] ?? 0) + 1;
  }
  final sourceIndex = pointerIndex(source);
  for (final comment in source.comments) {
    final path = sourceIndex[comment.owner] ?? '';
    if (touched.any((pointer) => _overlaps(path, pointer))) continue;
    final key = _commentKey(comment);
    final count = kept[key] ?? 0;
    if (count == 0) return false;
    kept[key] = count - 1;
  }
  return true;
}

/// The identity of a comment for the preservation
/// comparison: its kind and its exact text. Neither the
/// owner pointer nor the role takes part, because both may
/// change legitimately when a neighbour of the comment is
/// rewritten, and neither change loses a comment.
String _commentKey(CommentNode comment) => '${comment.kind.name}|${comment.text}';

bool _overlaps(String a, String b) => a.isEmpty || b.isEmpty
    ? a == b
    : (a == b || a.startsWith('$b/') || b.startsWith('$a/'));
