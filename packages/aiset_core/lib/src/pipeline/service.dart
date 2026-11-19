part of 'pipeline.dart';

/// The service: registration, the read views and the single write pipeline
/// (`SPEC.md` amendments 8, 9, 10, 11 and 14).
///
/// One document, one authoritative source, one write path. Everything that
/// changes a stored configuration goes through [applyOperations] — the
/// editor's draft, an AI proposal, a doctor repair, a host integration — and
/// the pipeline order is the amendment's:
///
/// ```text
/// authorize → revisions → candidate → resolve → validate → preserve
///           → probe → recheck → commit → apply → audit
/// ```
///
/// Three properties the acceptance IDs test:
///
/// * **A dry run or any pre-commit failure leaves the source
///   byte-for-byte unchanged** (`SPEC.md` amendment 3 write rule 7). Nothing
///   before **commit** touches the store, and nothing after it can be
///   undone by a later stage.
/// * **A successful save is not a successful runtime apply.** A failed
///   application handler answers `stored = true` with `apply_failed`; the
///   library never presents a written file as unsaved (`SPEC.md` amendment 8,
///   APP-01).
/// * **The revision pair is a precondition, not an optimisation.** An absent
///   pair is `REVISION_REQUIRED` and a stale one is `REVISION_CONFLICT`;
///   the store is re-read and the exact candidate re-validated immediately
///   before the conditional write, so a long pre-commit probe cannot let a
///   stale candidate win.
///
/// Writes are serialized inside one service by a single in-isolate
/// [Completer]-based lock. That is deliberately NOT sold as
/// cross-context concurrency: such a claim belongs to an adapter that provides
/// compare-and-swap and declares the capability (`SPEC.md` amendments 8 and
/// 10, STO-01), and the pipeline refuses to write through an adapter that
/// declares no conditional write at all unless the host explicitly
/// accepted that limited single-writer mode.
///
/// A rejection is a value, not an exception: [applyOperations],
/// [setValue] and [validateValue] answer with an [AisetWriteResult] or
/// [AisetValidationResult] whose `failure` is the stable code. Only a
/// caller error — an unregistered document id, an anonymous
/// principal where one is required — throws [AisetFailure] before the
/// pipeline runs.
final class AisetService {
  /// Creates a service.
  AisetService({
    this.limits = Limits.defaultProfile,
    this.callbackTimeout = const Duration(seconds: 30),
    AuditSink? audit,
  }) : _auditSink = audit;

  /// The resource limits of every validation this service
  /// performs (`SPEC.md` amendment 26).
  final Limits limits;

  /// The bound on every host callback. A null value bounds nothing and is
  /// only correct in a test.
  final Duration? callbackTimeout;

  final AuditSink? _auditSink;
  final Map<String, AisetDocumentRegistration> _documents = {};
  final Map<String, AisetSnapshot> _states = {};
  final Map<String, Object?> _activeTrees = {};
  final SubscriptionRegistry _subscriptions = SubscriptionRegistry();
  final List<ProbeCallback> _probes = [];
  final List<AfterSaveCallback> _afterSave = [];
  final List<ApplicationCallback> _application = [];

  /// Serialize this service's writes. One isolate owns
  /// the write path; cross-context safety comes from the
  /// adapter's compare-and-swap, not from here.
  Future<void> _writeGate = Future<void>.value();

  // -- registration ---------------------------------------------------------

  /// Registers [registration] under its document id.
  ///
  /// The host owns the allowlist: a client addresses a
  /// registered id and never a file path (`SPEC.md` amendments 2 and 11).
  /// Registering an id again replaces it and drops the
  /// cached state, which is what a descriptor reload looks like.
  void register(AisetDocumentRegistration registration) {
    _documents[registration.documentId] = registration;
    _states.remove(registration.documentId);
    _activeTrees.remove(registration.documentId);
    _audit('register', {
      'document': registration.documentId,
      'descriptor_revision': registration.descriptor.revision,
      'mode': registration.storage.capabilities.mode.label,
    });
  }

  /// The registered documents, sorted.
  List<String> listDocuments({required Principal principal}) {
    _require(principal, AisetPermission.readSource);
    return _documents.keys.toList()..sort();
  }

  /// The registration of [documentId].
  ///
  /// Throws `NOT_FOUND` for an id that was never registered: a
  /// document this service does not know about is not a storage failure
  /// and not an empty document either (`SPEC.md` amendment 11).
  AisetDocumentRegistration registrationOf(String documentId) {
    final registration = _documents[documentId];
    if (registration == null) {
      throw AisetFailure(AisetErrorCode.notFound, 'Unknown document \'$documentId\'');
    }
    return registration;
  }

  /// The compiled descriptor of [documentId].
  CompiledDescriptor descriptorOf(String documentId) =>
      registrationOf(documentId).descriptor;

  /// The current revision pair of [documentId], which is what a
  /// client reads before it stages a write.
  Future<RevisionPair> revisionPair(String documentId, {required Principal principal}) async =>
      (await load(documentId, principal: principal)).revisionPair;

  // -- callbacks and subscriptions -------------------------------------------

  /// Installs a pre-commit probe, which may veto a candidate
  /// (`SPEC.md` amendment 9).
  void onProbeChanges(ProbeCallback callback) => _probes.add(callback);

  /// Installs a post-commit observer, which cannot cancel a committed
  /// result.
  void onAfterSave(AfterSaveCallback callback) => _afterSave.add(callback);

  /// Installs the host's domain application handler for `live`
  /// and `reload` changes.
  void onApplication(ApplicationCallback callback) => _application.add(callback);

  /// The callback identities the registry revision is
  /// computed from: installing or removing a host callback
  /// changes what a prepared candidate means, so the pipeline re-checks
  /// it the way it re-checks the descriptor.
  List<String> get _callbackIdentities => [
        for (var index = 0; index < _probes.length; index++) 'probe:$index',
        for (var index = 0; index < _afterSave.length; index++) 'after_save:$index',
        for (var index = 0; index < _application.length; index++) 'application:$index',
      ];

  /// The revision of the installed host callbacks and
  /// descriptor bindings.
  String registryRevisionOf(AisetDocumentRegistration registration) => computeRegistryRevision(
        bindings: _descriptorBindings(registration),
        hosts: _callbackIdentities,
      );

  /// The names of the descriptor bindings this build can execute.
  ///
  /// A hook binding is recognized and never executed
  /// (`SPEC.md` amendment 9), so a change under one is
  /// `UNSUPPORTED_CAPABILITY` rather than a silent success. A semantic
  /// validator name has to be in the registry for the descriptor to be
  /// usable at all; `SPEC_.md` 33 defers the hook dispatcher,
  /// so the binding set here is the honest one.
  List<String> _descriptorBindings(AisetDocumentRegistration registration) {
    final bindings = <String>{};
    void walk(DescriptorNode? node) {
      if (node == null) return;
      for (final name in node.validators) {
        bindings.add('validator:$name');
      }
      if (node.hooks != null) bindings.add('hook:${node.path}');
      for (final child in (node.children ?? const <String, DescriptorNode>{}).values) {
        walk(child);
      }
      walk(node.additionalChildren);
      for (final option in node.optionNodes ?? const <DescriptorNode>[]) {
        walk(option);
      }
      walk(node.itemNode);
    }

    walk(registration.descriptor.root);
    return bindings.toList()..sort();
  }

  /// Subscribes [listener] to changes under [paths] of one document.
  ///
  /// The returned handle cancels the registration. [principal] decides
  /// what the subscriber may see: a changed path inside a
  /// secret subtree the principal may not read is never delivered,
  /// so a subscription cannot become a channel for
  /// disclosing a secret (`SPEC.md` amendments 9 and 26, SEC-01).
  SubscriptionHandle subscribe(
    String documentId,
    List<String> paths,
    ChangeListener listener, {
    required Principal principal,
  }) {
    registrationOf(documentId);
    _require(principal, AisetPermission.readEffective);
    final registration = registrationOf(documentId);
    return _subscriptions.subscribe(documentId, paths, listener, permissionFilter: (changed) {
      if (principal.has(AisetPermission.readSecret)) return true;
      final node = registration.descriptor.nodeAt(changed);
      return !(subtreeHasSecret(node) || _underSecretSubtree(registration, changed));
    });
  }

  /// Whether [pointer] lies inside a secret subtree its own node
  /// declaration does not show.
  bool _underSecretSubtree(AisetDocumentRegistration registration, String pointer) {
    for (final prefix in pointerPrefixes(pointer)) {
      final node = registration.descriptor.nodeAt(prefix);
      if (node != null && node.secret) return true;
    }
    return false;
  }

  // -- the candidate surface of SEC-01 -----------------------------------------

  /// The candidate source text as the RESULT reports it to [principal].
  ///
  /// A principal that may not read a declared secret subtree gets that subtree
  /// dropped from the reported text, which is the same rule the value views
  /// apply in [_authorized] and the reason [AisetSnapshot.sourceText] and
  /// [get] refuse this principal the raw bytes: the candidate of a
  /// document with a secret IS those bytes, so handing it to every
  /// caller made one surface answer what its sibling refuses
  /// (`SPEC.md` SEC-01 "on every surface", amendment 25's matrix line).
  ///
  /// Only what is REPORTED is projected: the committed candidate keeps
  /// every secret byte, and a principal with the secret read
  /// permission, or a document that declares no secret, gets the text
  /// back unchanged. `null` withholds the candidate entirely, which is
  /// the answer when there is no redactable form left to report —
  /// the whole document is an inaccessible secret, or a secret sits where
  /// dropping it cannot be spliced out.
  String? _candidateForPrincipal(
    String candidateText,
    AisetDocumentRegistration registration,
    Principal principal,
  ) {
    if (principal.has(AisetPermission.readSecret)) return candidateText;
    if (!subtreeHasSecret(registration.descriptor.root)) return candidateText;
    var out = candidateText;
    while (true) {
      final Json5Document document;
      try {
        document = Json5Document(out, origin: registration.documentId);
      } on Json5SourceException {
        // A candidate this engine cannot re-parse is not a text to
        // report a projection of; refusing it is the pipeline's own answer.
        return null;
      }
      final pointer = _firstInaccessibleSecret(document, registration);
      if (pointer == null) return out;
      final String dropped;
      try {
        dropped = document.applyRemove(pointer);
      } on Json5SourceException {
        // Nothing to cut a secret out of: the root itself, or a position the
        // splice refuses. Withhold rather than report the unredacted text.
        return null;
      }
      // The loop has to move: a secret that cannot be dropped is a
      // reason to withhold, not a reason to spin.
      if (dropped == out) return null;
      out = dropped;
    }
  }

  /// The outermost pointer of [document] whose declaration makes it a secret,
  /// or `null` when the document holds none.
  ///
  /// The compiler inherits `secret` into every descendant, so the first hit
  /// in document order is the outermost secret subtree and dropping it takes
  /// everything nested under it with it — one dropped entry per
  /// `secret_redacted` report on the value views. An undeclared key is
  /// answered by its parent's governance, so an extra key under a secret
  /// subtree is dropped with it rather than left behind.
  String? _firstInaccessibleSecret(
    Json5Document document,
    AisetDocumentRegistration registration,
  ) {
    for (final pointer in document.paths()) {
      if (_governingNode(registration.descriptor, pointer)?.secret ?? false) return pointer;
    }
    return null;
  }

  /// The node the descriptor makes answerable for the value at [pointer]: its
  /// declared node, or — for a position the pointer lookup does not resolve,
  /// such as an undeclared key — the parent's governance (`SPEC_.md` 38,
  /// report A25).
  ///
  /// This is the ONE resolution every SEC-01 read surface answers the
  /// secret question with — the value views and the root gate of
  /// [_authorized], and the candidate-text projection — so a position cannot
  /// be secret to one surface and open to another.
  DescriptorNode? _governingNode(CompiledDescriptor descriptor, String pointer) =>
      descriptor.nodeAt(pointer) ??
      (pointer.isEmpty ? null : descriptor.nodeAt(parentPointerText(pointer)));

  // -- reads ------------------------------------------------------------------

  /// The current snapshot of [documentId], read from the
  /// authoritative source and cached.
  ///
  /// Four different results are kept distinct, as amendment 11
  /// requires: an unregistered id (`NOT_FOUND`, thrown by
  /// [registrationOf]), an absent document (`NOT_FOUND` from the store), an
  /// invalid source (a snapshot with [AisetSnapshot.invalidOnDisk]
  /// set, which never authorizes a seed overwrite), and a
  /// storage failure (`STORAGE_ERROR`, propagated, never treated as
  /// absent).
  Future<AisetSnapshot> load(String documentId, {required Principal principal}) async {
    _require(principal, AisetPermission.readEffective);
    final cached = _states[documentId];
    if (cached != null) return _authorized(cached, principal);
    return _authorized(await _reload(documentId), principal);
  }

  /// Re-reads the authoritative source and adopts a valid external
  /// edit (`SPEC.md` amendment 11).
  Future<AisetSnapshot> reread(String documentId, {required Principal principal}) async {
    _require(principal, AisetPermission.readEffective);
    return _authorized(await _reload(documentId), principal);
  }

  Future<AisetSnapshot> _reload(String documentId) async {
    final registration = registrationOf(documentId);
    return _adoptRead(registration, await registration.storage.read());
  }

  /// Builds and caches the state from an [stored] document the
  /// caller has already read, so a commit path that just read the
  /// store re-reads it once, not twice.
  ///
  /// The active revision and the active tree are the
  /// APPLICATION's bookkeeping and survive the adoption:
  /// refreshing the state says what the source holds,
  /// not what the host has applied.
  Future<AisetSnapshot> _adoptRead(
      AisetDocumentRegistration registration, AisetStoredDocument stored) async {
    final documentId = registration.documentId;
    final state = await buildSnapshot(
      registration: registration,
      sourceText: stored.sourceText,
      sourceRevision: stored.revision,
      activeTree: _activeTrees[documentId],
      activeRevision: _states[documentId]?.activeRevision ?? stored.revision,
      loadedFrom: stored.loadedFrom,
      limits: limits,
      registryRevision: registryRevisionOf(registration),
    );
    _states[documentId] = state;
    _activeTrees.putIfAbsent(documentId, () => state.effectiveTree);
    if (state.invalidOnDisk) {
      _audit('invalid_document', {'document': documentId, 'reason': state.invalidReason});
    }
    return state;
  }

  /// The stored, effective and active values at [pointer], with
  /// provenance (`SPEC.md` amendments 2, 4 and 6).
  ///
  /// A path inside a secret subtree is refused with
  /// `SECRET_ACCESS_DENIED` rather than answered with a redacted
  /// fragment: a redacted subtree would still disclose its shape.
  Future<AisetValueResult> get(
    String documentId,
    String pointer, {
    required Principal principal,
    bool effective = true,
  }) async {
    final registration = registrationOf(documentId);
    _require(principal, effective ? AisetPermission.readEffective : AisetPermission.readSource);
    final node = registration.descriptor.nodeAt(pointer);
    if (node == null && pointer.isNotEmpty) {
      throw AisetFailure(
          AisetErrorCode.notFound, 'Path \'$pointer\' is not declared by the descriptor');
    }
    final snapshot = await load(documentId, principal: principal);
    if (!principal.has(AisetPermission.readSecret) && subtreeHasSecret(node)) {
      throw AisetFailure(AisetErrorCode.secretAccessDenied,
          'Path \'$pointer\' contains an inaccessible secret; a redacted fragment is not '
          'returned');
    }
    final stored = lookupStored(snapshot.storedTree, pointer);
    final resolved = lookupStored(snapshot.effectiveTree, pointer);
    final active = lookupStored(snapshot.activeTree, pointer);
    // The exact source slice is part of the document
    // text, which a redacted copy does not expose: a
    // non-secret path under a document that declares a secret
    // elsewhere still reports its values, and its source text is simply
    // not available to this principal.
    final slice = snapshot.rawSourceVisible ? sourceSliceAt(snapshot.document, pointer) : null;
    final applied = !isMissing(stored) ? false : node?.hasDefault ?? false;
    // Absent with no default is not a value with an origin:
    // the position holds nothing, and inventing a
    // `file` provenance for it would read as a stored value.
    final provenance = isMissing(stored) && !applied
        ? null
        : snapshot.provenance[pointer] ??
            (applied
                ? const Provenance.defaulted()
                : (pointer.isEmpty ? const Provenance.file() : const Provenance.file()));
    return AisetValueResult(
      document: documentId,
      path: pointer,
      exists: !isMissing(stored),
      sourceText: slice,
      storedValue: stored,
      effective: isMissing(resolved) ? null : resolved,
      active: isMissing(active) ? null : active,
      defaultApplied: applied,
      provenance: provenance,
      revision: snapshot.sourceRevision,
      descriptorRevision: snapshot.descriptorRevision,
      applyPolicy: ApplyPolicy.tryParse(node?.apply) ?? ApplyPolicy.restart,
      readOnly: node?.readOnly ?? false,
      secret: node?.secret ?? false,
      required: node?.required ?? false,
      constValue: node?.hasConst ?? false,
    );
  }

  /// The whole-document [AisetSnapshot] as the principal may see
  /// it: the ONE authorization projection every snapshot-returning surface
  /// answers through — [load], [reread], [confirmApplied] and the
  /// bootstrap's reported snapshots, which reach it through the
  /// library-internal [authorizeSnapshotFor] seam (the recovered
  /// last-known-good fallback AND the `startedEmpty` placeholder,
  /// finding R2-03b).
  ///
  /// A principal without the secret read permission
  /// receives a tree in which every secret subtree is absent, and one
  /// `secret_redacted` issue per redacted pointer naming the path and
  /// nothing else. When the ROOT itself is an inaccessible secret there is
  /// nothing left to answer with: the snapshot is fully withheld — an
  /// absent (`resolverMissing`) tree, no provenance, one `secret_redacted`
  /// report at the root pointer and [AisetSnapshot.rawSourceVisible]
  /// false — which is the answer [get] already gives that pointer with
  /// `SECRET_ACCESS_DENIED` and the answer [AisetSnapshot.sourceText]
  /// already gives by refusing (finding R2-02: three surfaces must not give
  /// three answers, and SEC-01 requires the secret to be unavailable "on
  /// every surface"; the candidate surface already withholds for exactly this
  /// reason, because a secret root has no redactable form).
  /// The executed baseline hands the same
  /// effective tree to every authenticated principal, which
  /// defeats the permission (`SPEC_.md` 38, `SPEC.md`
  /// amendment 26 / SEC-01); the corrected view is what
  /// `SEC-01` requires, and the difference is pinned by the pipeline
  /// corpus.
  AisetSnapshot _authorized(AisetSnapshot snapshot, Principal principal) {
    if (principal.has(AisetPermission.readSecret)) return snapshot;
    final registration = registrationOf(snapshot.documentId);
    // The root gate asks the SAME `_governingNode` the object-member branch,
    // the array-item branch and the candidate projection ask, so a root cannot
    // be secret to one surface and open to another. Without it the filter
    // below descends only maps and lists: a secret on a scalar or
    // otherwise non-container root answers nothing redacted, and the
    // `redacted.isEmpty` early return hands the whole value back.
    if (_governingNode(registration.descriptor, '')?.secret ?? false) {
      // Idempotent: a root-secret document has no partially
      // visible form, so a copy that is already not raw-visible is
      // already withheld, and re-projecting it must not report the
      // same root twice.
      return snapshot.rawSourceVisible ? _withheld(snapshot) : snapshot;
    }
    final redacted = <String>{};
    Object? filter(Object? value, String path) {
      if (isObjectValue(value)) {
        final map = (value! as Map<Object?, Object?>).cast<Object?, Object?>();
        final out = <String, Object?>{};
        for (final entry in map.entries) {
          final key = entry.key! as String;
          final childPath = '$path/${escapeToken(key)}';
          final child = _governingNode(registration.descriptor, childPath);
          if (child != null && child.secret) {
            // A secret node's whole subtree goes with it: the
            // compiler inherits `secret` into the descendants, so
            // the outermost secret pointer is the one reported.
            redacted.add(childPath);
            continue;
          }
          final kept = filter(entry.value, childPath);
          if (!isMissing(kept)) out[key] = kept;
        }
        return out;
      }
      if (value is List) {
        final kept = <Object?>[];
        for (var index = 0; index < value.length; index++) {
          final itemPath = '$path/$index';
          if (_governingNode(registration.descriptor, itemPath)?.secret ?? false) {
            // The item's governing node answers exactly like the object
            // branch's `nodeAt` did for a member (`_governingNode`
            // is the ONE resolution shared with the candidate projection, so
            // the two surfaces cannot drift). A secret item is
            // DROPPED and the later indices shift, not placeholdered:
            // this is the shape the candidate-text projection already reports
            // for this document (it splices the element out with
            // `applyRemove`), a placeholder would fabricate an element
            // and even its count, and a marker string would
            // violate the item node's declared type for every typed
            // consumer of the tree — absence is this product's established
            // redaction vocabulary (see "the redaction removes the SHAPE"
            // in the functional suite). What the drop does cost is
            // that `get` reads the redacted tree, so an open item past a
            // dropped one answers absent at its ORIGINAL pointer; that
            // is confined to `children_options` arrays whose governance is
            // positional, and the `secret_redacted` report names the original
            // pointer so a caller can reconcile. Reported to the coordinator.
            redacted.add(itemPath);
            continue;
          }
          kept.add(filter(value[index], itemPath));
        }
        return kept;
      }
      return value;
    }

    final effective = filter(snapshot.effectiveTree, '');
    final active = filter(snapshot.activeTree, '');
    final stored = filter(snapshot.storedTree, '');
    // The filter runs over three views of the same
    // document; one redaction report per secret path.
    if (redacted.isEmpty) return snapshot;
    final paths = redacted.toList()..sort();
    return AisetSnapshot(
      documentId: snapshot.documentId,
      sourceText: snapshot.sourceText,
      storedTree: stored,
      effectiveTree: effective,
      activeTree: active,
      provenance: {
        for (final entry in snapshot.provenance.entries)
          if (!redacted.any((path) => _overlaps(entry.key, path))) entry.key: entry.value,
      },
      sourceRevision: snapshot.sourceRevision,
      descriptorRevision: snapshot.descriptorRevision,
      activeRevision: snapshot.activeRevision,
      layersRevision: snapshot.layersRevision,
      resolverRevision: snapshot.resolverRevision,
      registryRevision: snapshot.registryRevision,
      issues: [
        ...snapshot.issues,
        for (final path in paths)
          AisetIssue(
            rule: 'secret_redacted',
            path: path,
            message: 'A secret subtree is not available to this principal',
            severity: AisetSeverity.warning,
          ),
      ],
      loadedFrom: snapshot.loadedFrom,
      invalidOnDisk: snapshot.invalidOnDisk,
      invalidReason: snapshot.invalidReason,
      rawSourceVisible: false,
      document: snapshot.document,
    );
  }

  /// The fully-withheld form of [snapshot] for a principal that may not
  /// read the secret its ROOT declares: every value view is absent
  /// rather than redacted (there is no open position left inside a secret
  /// root — the compiler inherits `secret` into every descendant), the
  /// provenance map is empty, the raw source is not visible, and ONE
  /// `secret_redacted` report names the root pointer.
  ///
  /// This is the answer [get] gives the same pointer with
  /// `SECRET_ACCESS_DENIED` and the answer [AisetSnapshot.sourceText] gives by
  /// refusing; a snapshot cannot throw at construction, so it says the same
  /// thing with absence plus the report. Built only by
  /// [_authorized], which is the one place the secret question is asked.
  AisetSnapshot _withheld(AisetSnapshot snapshot) => AisetSnapshot(
        documentId: snapshot.documentId,
        sourceText: snapshot.sourceText,
        storedTree: resolverMissing,
        effectiveTree: resolverMissing,
        activeTree: resolverMissing,
        provenance: const {},
        sourceRevision: snapshot.sourceRevision,
        descriptorRevision: snapshot.descriptorRevision,
        activeRevision: snapshot.activeRevision,
        layersRevision: snapshot.layersRevision,
        resolverRevision: snapshot.resolverRevision,
        registryRevision: snapshot.registryRevision,
        issues: [
          ...snapshot.issues,
          const AisetIssue(
            rule: 'secret_redacted',
            path: '',
            message: 'A secret subtree is not available to this principal',
            severity: AisetSeverity.warning,
          ),
        ],
        loadedFrom: snapshot.loadedFrom,
        invalidOnDisk: snapshot.invalidOnDisk,
        invalidReason: snapshot.invalidReason,
        rawSourceVisible: false,
        document: snapshot.document,
      );

  // -- the pipeline -----------------------------------------------------------

  /// The one write entry point: authorize, check revisions,
  /// build and validate one candidate, probe, recheck, commit, apply, audit.
  ///
  /// [operations] apply sequentially to a single candidate, so a later
  /// operation sees what an earlier one created —
  /// create-the-container-then-fill-it works inside one batch — and the whole
  /// batch is saved by one conditional write or not at all
  /// (`SPEC.md` amendment 8). It is not a distributed transaction and
  /// performs no rollback of external actions.
  ///
  /// [dryRun] stops the pipeline after the validation and
  /// preservation stages: it answers with the candidate text and the
  /// issues it would produce, runs no probe, writes nothing, and
  /// notifies nobody.
  Future<AisetWriteResult> applyOperations(
    String documentId,
    List<AisetOperation> operations, {
    required RevisionPair expected,
    required Principal principal,
    bool dryRun = false,
  }) async {
    final registration = registrationOf(documentId);
    // -- authorize ---------------------------------------------------------
    final permission = dryRun ? AisetPermission.validate : AisetPermission.write;
    if (!principal.has(permission)) {
      return _refused(registration,
          AisetFailure(AisetErrorCode.forbidden, 'Principal lacks the $permission permission'));
    }
    if (operations.isEmpty) {
      return _refused(registration,
          AisetFailure(AisetErrorCode.badRequest, 'At least one operation is required'));
    }
    // -- revisions ---------------------------------------------------------
    final state = _states[documentId] ?? await _reload(documentId);
    final revisionFailure = _checkPair(state, expected);
    if (revisionFailure != null) return _refused(registration, revisionFailure);

    final layers = registration.layersRevision;
    final resolver = computeResolverRevision(registration.resolver);
    final registry = registryRevisionOf(registration);

    // -- candidate → resolve → validate → preserve -------------------------
    final outcome = buildCandidate(
      text: state.sourceText,
      operations: operations,
      registration: registration,
      principal: principal,
      limits: limits,
    );
    if (outcome.failure != null) {
      // A permission denial is the answer of the whole
      // call: it is about who is asking, and the batch did not
      // get far enough to have a candidate.
      return _refused(registration, outcome.failure!,
          issues: outcome.issues.items,
          candidateText: outcome.candidateText == null
              ? null
              : _candidateForPrincipal(outcome.candidateText!, registration, principal));
    }
    if (outcome.hasPreservationConflict) {
      return _refused(
        registration,
        AisetFailure(
          AisetErrorCode.commentPreservationConflict,
          'The candidate cannot preserve the comments of the source it edits',
          detail: 'pointer ${outcome.preservationConflict}',
        ),
        issues: outcome.issues.items,
        candidateText: outcome.candidateText == null
            ? null
            : _candidateForPrincipal(outcome.candidateText!, registration, principal),
      );
    }
    final candidateText = outcome.candidateText;
    final candidateDocument = outcome.candidateDocument;
    // What the RESULT reports to this principal, projected by SEC-01.
    // The pipeline below keeps committing and re-validating the exact
    // [candidateText] bytes; only the reported field is the projection.
    final reportedCandidate = candidateText == null
        ? null
        : _candidateForPrincipal(candidateText, registration, principal);
    if (candidateText == null || candidateDocument == null) {
      if (dryRun) {
        return AisetWriteResult(
          document: documentId,
          stored: false,
          revision: state.sourceRevision,
          descriptorRevision: state.descriptorRevision,
          activeRevision: state.activeRevision,
          applicationState: null,
          changedPaths: const [],
          issues: outcome.issues.items,
          layerRevision: layers,
          resolverRevision: resolver,
          registryRevision: registry,
        );
      }
      return _refused(registration,
          AisetFailure(AisetErrorCode.validationError, 'Staged operations are invalid',
              issues: outcome.issues.errors),
          issues: outcome.issues.items);
    }
    if (outcome.hasErrors) {
      if (dryRun) {
        // A dry run reports rather than refuses: the caller asked
        // what would happen, and an invalid batch is the answer
        // to that question. It stores nothing and
        // notifies nobody either way.
        return AisetWriteResult(
          document: documentId,
          stored: false,
          revision: state.sourceRevision,
          descriptorRevision: state.descriptorRevision,
          activeRevision: state.activeRevision,
          applicationState: null,
          changedPaths: const [],
          issues: outcome.issues.items,
          candidateText: reportedCandidate,
          layerRevision: layers,
          resolverRevision: resolver,
          registryRevision: registry,
        );
      }
      return _refused(
          registration,
          AisetFailure(AisetErrorCode.validationError, 'Staged operations are invalid',
              issues: outcome.issues.errors),
          issues: outcome.issues.items,
          candidateText: reportedCandidate);
    }
    final changedPaths =
        batchChangedPaths(state.document, candidateDocument, operations);

    if (dryRun) {
      // The pipeline stops here: no probe, no
      // recheck, no commit, no apply, no audit, no notification, and
      // the stored source is byte-identical.
      //
      // A dry run reports no changed paths: nothing changed.
      // The batch paths are computed only when a write is about
      // to commit, which is exactly what the executed
      // baseline does (its `OperationsResult` leaves `changed_paths` empty on
      // the `dry_run` early return). `SPEC.md` amendment 3
      // write rule 7 fixes the byte-identity, and no amendment requires a
      // dry run to advertise the paths it did not touch.
      return AisetWriteResult(
        document: documentId,
        stored: false,
        revision: state.sourceRevision,
        descriptorRevision: state.descriptorRevision,
        activeRevision: state.activeRevision,
        applicationState: null,
        changedPaths: const [],
        issues: outcome.issues.items,
        candidateText: reportedCandidate,
        layerRevision: layers,
        resolverRevision: resolver,
        registryRevision: registry,
      );
    }

    // -- probe -------------------------------------------------------------
    final probeFailure = await _runProbes(state, candidateText, changedPaths);
    if (probeFailure != null) {
      return _refused(registration, probeFailure,
          issues: outcome.issues.items, candidateText: reportedCandidate);
    }

    // -- the write, serialized inside this service -------------------
    // The gate holds the recheck, the conditional write, the application
    // handler and the audit of the commit, and NOTHING ELSE:
    // `_commit` returns the prepared notification and the delivery below
    // runs after the gate is released while still staying inside
    // this Future, so the external order
    // "listeners first, then the caller's result" is unchanged
    // (finding R2-05). A listener that writes this same document used to
    // wait for a lock the saving call held while it waited for the
    // listener, i.e. a guaranteed 30-second stall (or a deadlock
    // with `callbackTimeout: null`) for the documented
    // "subscribe, then react" host pattern.
    final committed = await _awaitWrite(() => _commit(
          registration: registration,
          state: state,
          expected: expected,
          candidateText: candidateText,
          changedPaths: changedPaths,
          issues: outcome.issues.items,
          principal: principal,
          captured: (layers: layers, resolver: resolver, registry: registry),
        ));
    final delivery = committed.delivery;
    if (delivery != null) await _deliver(delivery);
    return committed.result;
  }

  /// Convenience for the single-pointer write the editor's
  /// field commit performs: one `set` operation through the same
  /// pipeline, with the same guarantees.
  Future<AisetWriteResult> setValue(
    String documentId,
    String pointer,
    String valueText, {
    required RevisionPair expected,
    required Principal principal,
    bool dryRun = false,
  }) =>
      applyOperations(
        documentId,
        [AisetOperation(kind: AisetOperationKind.set, path: pointer, valueText: valueText)],
        expected: expected,
        principal: principal,
        dryRun: dryRun,
      );

  /// Validates one submitted value at [pointer] without
  /// building or writing a candidate (`SPEC.md` amendments 8 and 14).
  Future<AisetValidationResult> validateValue(
    String documentId,
    String pointer,
    String valueText, {
    required RevisionPair expected,
    required Principal principal,
  }) async {
    final registration = registrationOf(documentId);
    if (!principal.has(AisetPermission.validate)) {
      throw AisetFailure(
          AisetErrorCode.forbidden, 'Principal lacks the ${AisetPermission.validate} permission');
    }
    final state = _states[documentId] ?? await _reload(documentId);
    final failure = _checkPair(state, expected);
    if (failure != null) {
      return AisetValidationResult(
        document: documentId,
        valid: false,
        preservable: failure.code != AisetErrorCode.commentPreservationConflict,
        issues: failure.issues,
        revision: state.sourceRevision,
        descriptorRevision: state.descriptorRevision,
      );
    }
    final outcome = buildCandidate(
      text: state.sourceText,
      operations: [
        AisetOperation(kind: AisetOperationKind.set, path: pointer, valueText: valueText),
      ],
      registration: registration,
      principal: principal,
      limits: limits,
    );
    final issues = outcome.issues;
    issues.locateWith((path) => locatePointer(
        outcome.candidateDocument ?? state.document, path));
    return AisetValidationResult(
      document: documentId,
      valid: !issues.hasErrors && !outcome.hasPreservationConflict,
      preservable: !outcome.hasPreservationConflict,
      issues: issues.items,
      revision: state.sourceRevision,
      descriptorRevision: state.descriptorRevision,
      candidateText: outcome.candidateText == null
          ? null
          : _candidateForPrincipal(outcome.candidateText!, registration, principal),
    );
  }

  /// Validates a whole candidate source against the
  /// document's descriptor, writing nothing (`SPEC.md` amendments 8
  /// and 12: an import or a Save As preview).
  Future<AisetValidationResult> validateDocumentSource(
    String documentId,
    String source, {
    required Principal principal,
  }) async {
    final registration = registrationOf(documentId);
    _require(principal, AisetPermission.validate);
    final state = _states[documentId] ?? await _reload(documentId);
    Json5Document candidate;
    try {
      candidate = Json5Document(source, origin: documentId);
    } on Json5SourceException catch (error) {
      return AisetValidationResult(
        document: documentId,
        valid: false,
        preservable: true,
        issues: [AisetIssue(rule: 'parse', path: '', message: error.message)],
        revision: state.sourceRevision,
        descriptorRevision: state.descriptorRevision,
      );
    }
    final stored = candidate.storedValue();
    final issues = AisetIssueList();
    issues.addAll(_resolveAndValidate(stored, registration, limits));
    // An external candidate is stored verbatim, so it is
    // preservable by definition: the preservation contract binds
    // an edit to a source, and this call changes
    // nothing. It is reported true, not assumed true by an
    // empty comparison.
    const preservable = true;
    return AisetValidationResult(
      document: documentId,
      valid: !issues.hasErrors,
      preservable: preservable,
      issues: issues.items,
      revision: state.sourceRevision,
      descriptorRevision: state.descriptorRevision,
      candidateText: source,
    );
  }

  /// The host's confirmation that it applied a reload or restart
  /// (`SPEC.md` amendment 8: "the host calls a public confirmation of a
  /// successful reload or restart, after which the active snapshot is
  /// updated").
  ///
  /// Until then [AisetSnapshot.activeRevision] lags behind the stored
  /// revision and the editor shows pending application separately from
  /// validation errors. Confirming an unknown or stale revision is
  /// `REVISION_CONFLICT`: a host cannot mark a document active that
  /// was not the one it read.
  ///
  /// Confirming is a WRITE act, so it needs the write permission
  /// (finding R2-01): the caller is by definition the host that wrote the
  /// revision, and amendment 8 hands this command to the host, not to a
  /// reader. A read-only principal that could confirm could move
  /// the active state of a document it may not change.
  ///
  /// The returned snapshot is the authorized projection of the new state,
  /// exactly the copy [load] would answer (SEC-01 "on every surface"):
  /// confirming with a write-only, no-secret-read principal reports that the
  /// revision applied, not what the secret values are. The internal
  /// bookkeeping — the active tree and the cached state — runs on the FULL
  /// snapshot, so a later read by a permitted principal still sees
  /// every value; only what THIS call returns is projected.
  Future<AisetSnapshot> confirmApplied(
    String documentId,
    String revision, {
    required Principal principal,
  }) async {
    final registration = registrationOf(documentId);
    _require(principal, AisetPermission.write);
    final state = _states[documentId] ?? await _reload(documentId);
    if (state.sourceRevision != revision) {
      throw AisetFailure(
        AisetErrorCode.revisionConflict,
        'The confirmed revision is not the stored one',
        detail: 'stored=${state.sourceRevision}',
      );
    }
    _activeTrees[documentId] = state.effectiveTree;
    final active = AisetSnapshot(
      documentId: state.documentId,
      sourceText: state.sourceText,
      storedTree: state.storedTree,
      effectiveTree: state.effectiveTree,
      activeTree: state.effectiveTree,
      provenance: state.provenance,
      sourceRevision: state.sourceRevision,
      descriptorRevision: state.descriptorRevision,
      activeRevision: revision,
      layersRevision: state.layersRevision,
      resolverRevision: state.resolverRevision,
      registryRevision: state.registryRevision,
      issues: state.issues,
      loadedFrom: state.loadedFrom,
      invalidOnDisk: state.invalidOnDisk,
      invalidReason: state.invalidReason,
      document: state.document,
    );
    _states[documentId] = active;
    _audit('application_confirmed', {
      'document': documentId,
      'revision': revision,
      'mode': registration.storage.capabilities.mode.label,
    });
    // The stored state above is the full snapshot; this is the
    // answer to the caller, through the ONE projection `load` and `reread`
    // use. It is idempotent, so projecting the cached copy later
    // reports the same secret pointers once, not twice.
    return _authorized(active, principal);
  }

  // -- pipeline internals ---------------------------------------------------------

  /// The `REVISION_REQUIRED` / `REVISION_CONFLICT`
  /// precondition of a revision-bound operation (`SPEC.md` amendment 8).
  AisetFailure? _checkPair(AisetSnapshot state, RevisionPair expected) {
    if (!expected.isComplete) {
      return AisetFailure(
        AisetErrorCode.revisionRequired,
        'The expected source and descriptor revisions are required',
      );
    }
    if (expected.source != state.sourceRevision) {
      return AisetFailure(
        AisetErrorCode.revisionConflict,
        'Stale source revision; re-read the document before saving',
        detail: 'current=${state.sourceRevision} client=${expected.source}',
      );
    }
    if (expected.descriptor != state.descriptorRevision) {
      return AisetFailure(
        AisetErrorCode.revisionConflict,
        'Stale descriptor revision; reload the descriptor before saving',
        detail: 'current=${state.descriptorRevision} client=${expected.descriptor}',
      );
    }
    return null;
  }

  /// Runs the pre-commit probes in registration order
  /// under [callbackTimeout].
  ///
  /// A probe runs before the write and outside the lock; a long
  /// asynchronous probe therefore never holds a storage
  /// lock (`SPEC.md` amendment 9). The first veto or failure
  /// ends the run.
  Future<AisetFailure?> _runProbes(
      AisetSnapshot state, String candidateText, List<String> changedPaths) async {
    if (_probes.isEmpty) return null;
    final Object? after;
    try {
      after = Json5Document(candidateText, origin: state.documentId).storedValue();
    } on Json5SourceException {
      return null;
    }
    final before = immutableTree(state.storedTree);
    final runner = CallbackRunner(timeout: callbackTimeout, audit: _audit);
    for (final probe in List<ProbeCallback>.of(_probes)) {
      final result = await runner.call<Object?>((cancel) => probe(
            before,
            immutableTree(after),
            List<String>.unmodifiable(changedPaths),
          ), name: 'probe_changes');
      switch (result.outcome) {
        case CallbackOutcome.timedOut:
          return AisetFailure(
            AisetErrorCode.callbackTimeout,
            'A pre-commit probe exceeded its bound',
            detail: '${callbackTimeout?.inMilliseconds ?? 0}ms',
          );
        case CallbackOutcome.failed:
          final error = result.error;
          if (error is AisetFailure) return error;
          return AisetFailure(
            AisetErrorCode.internalError,
            'A pre-commit probe failed',
            detail: '${error.runtimeType}',
          );
        case CallbackOutcome.completed:
        case CallbackOutcome.cancelled:
          final rejection = result.rejection;
          if (rejection != null) {
            return AisetFailure(AisetErrorCode.validationError, rejection.message,
                issues: rejection.issues);
          }
          if (result.outcome == CallbackOutcome.cancelled) {
            return AisetFailure(
                AisetErrorCode.callbackTimeout, 'A pre-commit probe was cancelled before the commit');
          }
      }
    }
    return null;
  }

  /// Serializes this service's commits.
  Future<T> _awaitWrite<T>(Future<T> Function() write) {
    final next = _writeGate.then((_) => write());
    _writeGate = next.then<void>((_) {}, onError: (_) {});
    return next;
  }

  /// recheck → commit → apply → audit, plus the
  /// NOTIFICATION IT PREPARES BUT DOES NOT DELIVER.
  ///
  /// The store is re-read and the exact candidate re-validated
  /// while the write gate is held, so a candidate prepared before a
  /// long probe is checked against the state that is about to be
  /// replaced. The internal layer, resolver and
  /// registry revisions captured at prepare time are verified here too.
  ///
  /// What runs inside the gate is everything that must not interleave
  /// with another write: the recheck, the conditional write, the
  /// application handler (whose outcome the committed result
  /// reports as `applicationState`, so it is part of the commit, not of
  /// the notification) and the audit of the commit. What does NOT run
  /// here is the delivery to subscriptions and post-commit observers:
  /// `_commit` hands the prepared `_Delivery` back and the caller
  /// delivers it once the gate is released, because a listener that writes the
  /// same document would otherwise wait for a lock the saving call holds
  /// while the saving call waits for the listener (finding R2-05).
  ///
  /// DECISION(notify-gate): the AUDIT stays inside the gate. Audit
  /// records are storage-adjacent facts about a commit that has
  /// already been established (`SPEC.md` amendment 14), and the audit
  /// sink is synchronous, so it can neither stall nor re-enter the
  /// pipeline; moving it would only reorder the host's audit trail
  /// relative to a concurrent writer's own `operations` record.
  /// Listener DELIVERY alone is what leaves the gate.
  Future<_CommitOutcome> _commit({
    required AisetDocumentRegistration registration,
    required AisetSnapshot state,
    required RevisionPair expected,
    required String candidateText,
    required List<String> changedPaths,
    required List<AisetIssue> issues,
    required Principal principal,
    required ({String layers, String resolver, String registry}) captured,
  }) async {
    final documentId = registration.documentId;
    final storage = registration.storage;
    // What the RESULT reports to this principal. The recheck and the
    // conditional write below run on the exact [candidateText]
    // bytes; only the reported field is the SEC-01 projection.
    final reportedCandidate = _candidateForPrincipal(candidateText, registration, principal);
    // -- recheck ---------------------------------------------------------------
    final current = await storage.read();
    if (current.revision != state.sourceRevision) {
      // An external write landed while the candidate was prepared.
      // The cached state adopts the read that just proved it
      // stale (amendment 8's re-read, finding R2-06): the refusal below
      // then reports the revision the source actually holds, and a
      // following [load] never re-serves the pre-conflict snapshot.
      // The adoption is best-effort: bytes this engine cannot
      // interpret must not turn the conflict REFUSAL into a raw
      // throw — the cache is invalidated instead, and the next
      // [load] reports the broken source the way it always has.
      try {
        await _adoptRead(registration, current);
      } on Object {
        _states.remove(documentId);
      }
      _audit('revision_conflict_on_commit', {
        'document': documentId,
        'client': state.sourceRevision,
        'stored': current.revision,
      });
      return _refusedCommit(
        registration,
        AisetFailure(
          AisetErrorCode.revisionConflict,
          'The document changed while the candidate was prepared; re-read before saving',
          detail: 'stored=${current.revision} client=${state.sourceRevision}',
        ),
        issues: issues,
        candidateText: reportedCandidate,
      );
    }
    final pairFailure = _checkPair(state, expected);
    if (pairFailure != null) {
      return _refusedCommit(registration, pairFailure,
          issues: issues, candidateText: reportedCandidate);
    }
    if (captured.layers != registration.layersRevision ||
        captured.resolver != computeResolverRevision(registration.resolver) ||
        captured.registry != registryRevisionOf(registration)) {
      return _refusedCommit(
        registration,
        AisetFailure(
          AisetErrorCode.revisionConflict,
          'A layer, resolver or registry input changed while the candidate was prepared',
          detail: 'recheck failed',
        ),
        issues: issues,
        candidateText: reportedCandidate,
      );
    }
    if (!storage.capabilities.conditionalWrite &&
        !registration.allowSingleWriterStorage) {
      return _refusedCommit(
        registration,
        AisetFailure(
          AisetErrorCode.unsupportedCapability,
          'The selected storage adapter provides no atomic conditional write, so a '
              'concurrent write cannot be refused safely',
          detail: storage.capabilities.note,
        ),
        issues: issues,
        candidateText: reportedCandidate,
      );
    }
    // The exact candidate is re-validated here, so a
    // candidate that was prepared before a long probe is
    // checked again against the state that is about to be replaced
    // (`SPEC.md` amendment 8: recheck snapshot, then commit).
    final revalidated = _revalidateText(registration, candidateText, storage);
    if (revalidated != null) {
      return _refusedCommit(registration, revalidated,
          issues: issues, candidateText: reportedCandidate);
    }
    // -- commit ----------------------------------------------------------------
    final commit = await storage.compareAndSwap(
        expectedRevision: current.revision, sourceText: candidateText);
    if (!commit.isCommitted) {
      if (commit.status == AisetCommitStatus.uncertain) {
        // The state is re-read rather than the write
        // repeated blindly (`SPEC.md` amendment 8).
        // The re-read is REAL (finding R2-06): the source is read
        // once more and the internal state adopts what it now
        // holds, so the refusal reports the CURRENT stored
        // revision and a following [load] reflects the stored
        // bytes instead of the stale pre-write snapshot. A re-read
        // that fails or answers bytes this engine cannot
        // interpret leaves the cache INVALIDATED rather
        // than re-asserting a view known to be uncertain: the next
        // [load] fetches fresh, and the refusal says the
        // revision was not established. The write is never repeated.
        Object? reReadError;
        try {
          await _adoptRead(registration, await storage.read());
        } on Object catch (error) {
          reReadError = error;
          _states.remove(documentId);
        }
        final refreshed = _states[documentId];
        _audit('commit_uncertain', {
          'document': documentId,
          'stored': refreshed?.sourceRevision ?? current.revision,
          if (reReadError != null) 're_read': _reReadErrorLabel(reReadError),
        });
        final detail = [
          if (commit.detail.isNotEmpty) commit.detail,
          if (refreshed != null)
            're-read established stored revision ${refreshed.sourceRevision}',
          if (reReadError != null)
            'the re-read failed (${_reReadErrorLabel(reReadError)}); the state is '
                'invalidated, not re-asserted',
        ].join('; ');
        return _refusedCommit(
          registration,
          AisetFailure(
            AisetErrorCode.storageError,
            'The outcome of the write could not be established; the document state is '
                're-read instead of the write being repeated',
            detail: detail,
          ),
          issues: issues,
          candidateText: reportedCandidate,
          commit: commit.report,
        );
      }
      return _refusedCommit(
        registration,
        AisetFailure(
          commit.status == AisetCommitStatus.revisionConflict
              ? AisetErrorCode.revisionConflict
              : AisetErrorCode.storageError,
          commit.status == AisetCommitStatus.revisionConflict
              ? 'The document changed while the candidate was prepared; re-read before saving'
              : 'The document could not be persisted',
          detail: commit.detail,
        ),
        issues: issues,
        candidateText: reportedCandidate,
        commit: commit.report,
      );
    }
    final newRevision = commit.revision ?? sourceRevisionOfText(candidateText);
    // DECISION(loaded-from-precise-token): `loadedFrom` is per-load
    // provenance and its authoritative carrier is the adapter's precise
    // token on the stored document
    // (`AisetStoredDocument.loadedFrom`); the capabilities
    // `mode.label` is the COARSER storage-category spelling
    // (`local`, `memory`, …) and belongs to the audit and bootstrap
    // reports, not to the snapshot's provenance. The commit re-read
    // above already holds the adapter's own answer for the
    // source, so the state built from just-committed bytes
    // reuses that precise token: it stays STABLE for the backend
    // across a boot read, an external-write reread, an adopted
    // re-read and this post-commit build, instead of drifting to
    // the coarse label after the first write.
    var newState = await buildSnapshot(
      registration: registration,
      sourceText: candidateText,
      sourceRevision: newRevision,
      activeTree: _activeTrees[documentId],
      activeRevision: state.activeRevision,
      loadedFrom: current.loadedFrom,
      limits: limits,
      registryRevision: captured.registry,
    );
    _states[documentId] = newState;

    // -- apply -----------------------------------------------------------------
    final policy = _requiredPolicy(registration, changedPaths);
    var application = switch (policy) {
      ApplyPolicy.live => ApplicationState.applied,
      ApplyPolicy.reload => ApplicationState.reloadRequired,
      ApplyPolicy.restart => ApplicationState.restartRequired,
    };
    if (_application.isNotEmpty && (policy == ApplyPolicy.live || policy == ApplyPolicy.reload)) {
      final runner = CallbackRunner(timeout: callbackTimeout, audit: _audit);
      final previous = immutableTree(state.effectiveTree);
      final next = immutableTree(newState.effectiveTree);
      for (final callback in List<ApplicationCallback>.of(_application)) {
        final result = await runner.call<void>(
            (cancel) => callback(previous, next, changedPaths),
            name: 'application');
        if (result.outcome != CallbackOutcome.completed) {
          application = ApplicationState.applyFailed;
          _audit('apply_failed', {
            'document': documentId,
            'outcome': result.outcome.name,
            if (result.error != null) 'error': '${result.error.runtimeType}',
          });
          break;
        }
      }
    }
    // `live` and a host confirmation are what moves
    // the active revision; a reload, restart or failed
    // apply leaves the application running on the revision it
    // actually holds (`SPEC.md` amendment 8, APP-01).
    var activeRevision = newState.activeRevision;
    if (application == ApplicationState.applied) {
      activeRevision = newRevision;
      _activeTrees[documentId] = newState.effectiveTree;
      newState = newState.withActive(
          newActiveRevision: newRevision, newActiveTree: newState.effectiveTree);
      _states[documentId] = newState;
    }

    // -- audit and the prepared notification ---------------------------------
    final event = ChangeEvent(
      document: documentId,
      changedPaths: changedPaths,
      previousRevision: state.sourceRevision,
      revision: newRevision,
      applicationState: application.label,
      activeRevision: activeRevision,
    );
    _audit('operations', {
      'document': documentId,
      'operations': [for (final operation in changedPaths) operation],
      'revision': newRevision,
      'application': application.label,
      'principal': principal.id,
    });
    final delivery = _Delivery(previous: state, next: newState, event: event);

    return _CommitOutcome.committed(
      delivery,
      AisetWriteResult(
        document: documentId,
        stored: true,
        revision: newRevision,
        descriptorRevision: registration.descriptor.revision,
        activeRevision: activeRevision,
        applicationState: application,
        changedPaths: changedPaths,
        issues: issues,
        candidateText: reportedCandidate,
        commit: commit.report ??
            CommitReport(
                committed: true, revision: newRevision, document: documentId),
        layerRevision: captured.layers,
        resolverRevision: captured.resolver,
        registryRevision: captured.registry,
      ),
    );
  }

  /// Re-parses, re-resolves and re-validates the exact bytes that are
  /// about to be stored, while the write gate is held.
  ///
  /// This is the amendment's "recheck snapshot" applied to the
  /// candidate itself: a descriptor, layer or resolver that
  /// changed during a long probe invalidates the prepared candidate
  /// here rather than after the store accepted it. Returns the refusal,
  /// or `null` when the candidate is still valid.
  AisetFailure? _revalidateText(
      AisetDocumentRegistration registration, String candidateText, AisetStorage storage) {
    final Json5Document candidate;
    try {
      candidate = Json5Document(candidateText, origin: registration.documentId);
    } on Json5SourceException catch (error) {
      return AisetFailure(AisetErrorCode.parseError, error.message,
          issues: [AisetIssue(rule: 'parse', path: '', message: error.message)]);
    }
    final issues = AisetIssueList();
    issues.addAll(_resolveAndValidate(candidate.storedValue(), registration, limits));
    if (issues.hasErrors) {
      return AisetFailure(AisetErrorCode.validationError, 'Candidate configuration is invalid',
          issues: issues.errors);
    }
    return null;
  }

  /// The strictest `apply` policy among the changed paths.
  ///
  /// `SPEC.md` amendment 8 fixes the two rules this implements:
  /// an undeclared path means `restart`, and the strictest policy
  /// among the changed paths determines the result. A changed path the
  /// descriptor governs contributes its declared policy; a changed path
  /// it does NOT govern contributes `restart`, so an undeclared
  /// key — including a `drop` of one — never rides a declared
  /// `live` path's policy in a mixed batch (finding R2-04: the A39 defect
  /// surviving for MIXED batches; the drop-only shape is pinned by the
  /// A39 divergence case).
  ///
  /// What counts as GOVERNED is the same question the secret gate asks,
  /// and it is answered the same way: [_governingNode] — the declared
  /// node, else the parent's governance. The choice is deliberate (reviewer
  /// brief T-60): positions `nodeAt` already resolves — declared
  /// nodes, keys admitted by `additional_children`, array indices, union
  /// children — are governed identically under both readings, and where
  /// only the parent resolves (a drift key under a closed object) the
  /// parent's inherited `apply` answers, exactly as it does for an
  /// explicitly declared child of the same parent, so one position cannot
  /// be secret-governed one way and apply-governed another. A path with NO
  /// governing node even through the parent — a deeper drift under a position
  /// the descriptor does not descend — contributes `restart`: strictest-safe,
  /// and this is the case `continue` used to silently drop.
  ApplyPolicy _requiredPolicy(AisetDocumentRegistration registration, List<String> changedPaths) {
    final policies = <ApplyPolicy>[];
    for (final changed in changedPaths) {
      final node = _governingNode(registration.descriptor, changed);
      if (node == null) {
        // Strictest-safe: nothing is answerable for this path,
        // so no declaration can promise the host it is live.
        policies.add(ApplyPolicy.restart);
        continue;
      }
      final policy = ApplyPolicy.tryParse(node.apply);
      if (policy != null) policies.add(policy);
    }
    if (policies.isEmpty) return ApplyPolicy.restart;
    return ApplyPolicy.strictestOf(policies);
  }

  /// What a committed write prepared for delivery, and the delivery
  /// itself, run by the CALLER of [_commit] once the write gate is
  /// released.
  ///
  /// Delivery is the subscriptions and the post-commit
  /// observers, in the documented order, after the commit and outside
  /// the lock (finding R2-05). A listener that fails is reported to
  /// the audit sink and never cancels the committed result
  /// (`SPEC.md` amendment 9). A subscription whose principal may not
  /// read a secret subtree is not delivered an event about that
  /// subtree at all.
  ///
  /// The caller awaits this before it answers, so the
  /// external order "the notifications of a save are delivered
  /// before that save's Future completes" holds exactly as it did
  /// before; only the lock no longer wraps the host.
  ///
  /// DECISION(notify-gate): the live subscription list, the
  /// path matching and the secret permission filter are all
  /// still evaluated at DELIVERY time, not captured at plan time, so
  /// moving the delivery did not freeze the registry
  /// snapshot a listener sees.
  Future<void> _deliver(_Delivery delivery) async {
    final runner = CallbackRunner(timeout: callbackTimeout, audit: _audit);
    final event = delivery.event;
    for (final subscription in _subscriptions.active) {
      if (subscription.document != event.document) continue;
      final matched = subscription.matches(event.changedPaths);
      if (matched.isEmpty) continue;
      final allowed = subscription.permissionFilter ?? (_) => true;
      if (matched.any((path) => !allowed(path))) {
        _audit('subscription_suppressed', {
          'document': event.document,
          'subscription': subscription.id,
          'reason': 'secret',
        });
        continue;
      }
      await runner.guarded((cancel) => subscription.listener(event), name: 'subscription');
    }
    if (_afterSave.isEmpty) return;
    final before = immutableTree(delivery.previous.storedTree);
    final after = immutableTree(delivery.next.storedTree);
    for (final callback in List<AfterSaveCallback>.of(_afterSave)) {
      await runner.guarded(
          (cancel) => callback(before, after, event.toMap()), name: 'after_save');
    }
  }

  /// The stable label a failed uncertain-commit re-read reports with:
  /// the failure's code, or the exception type for a read that
  /// threw outside the port contract. It names the class of the
  /// error, never a value (`SPEC.md` amendment 26).
  String _reReadErrorLabel(Object error) =>
      error is AisetFailure ? error.code : '${error.runtimeType}';

  AisetWriteResult _refused(
    AisetDocumentRegistration registration,
    AisetFailure failure, {
    List<AisetIssue> issues = const [],
    String? candidateText,
    CommitReport? commit,
  }) {
    final state = _states[registration.documentId];
    _audit('rejected', {
      'document': registration.documentId,
      'code': failure.code,
      if (failure.detail != null) 'detail': failure.detail,
    });
    return AisetWriteResult(
      document: registration.documentId,
      stored: false,
      revision: state?.sourceRevision ?? '',
      descriptorRevision: registration.descriptor.revision,
      activeRevision: state?.activeRevision ?? '',
      applicationState: null,
      changedPaths: const [],
      issues: issues,
      candidateText: candidateText,
      commit: commit,
      failure: failure,
    );
  }

  void _require(Principal principal, String permission) {
    if (!principal.has(permission)) {
      throw AisetFailure(
          AisetErrorCode.forbidden, 'Principal \'${principal.id}\' lacks $permission');
    }
  }

  /// A refusal inside [_commit]: nothing committed, so
  /// nothing is delivered. The notification of a save
  /// follows a commit and never a rejection.
  Future<_CommitOutcome> _refusedCommit(
    AisetDocumentRegistration registration,
    AisetFailure failure, {
    List<AisetIssue> issues = const [],
    String? candidateText,
    CommitReport? commit,
  }) async =>
      _CommitOutcome.refused(
        _refused(registration, failure,
            issues: issues, candidateText: candidateText, commit: commit),
      );

  void _audit(String name, Map<String, Object?> payload) {
    _auditSink?.call(name, Map<String, Object?>.unmodifiable(payload));
  }
}

/// What one [_commit] run ended with: the result the
/// caller answers with, and — for a COMMITTED run only — the
/// notification the caller delivers after it releases the write
/// gate (finding R2-05).
///
/// This is the whole point of the split: the commit
/// cannot both hold the lock and wait for a host listener, because a
/// listener that writes the same document waits for that same lock.
/// A refusal carries no [delivery] and
/// the caller performs no delivery for it.
final class _CommitOutcome {
  const _CommitOutcome.committed(this.delivery, this.result);
  const _CommitOutcome.refused(this.result) : delivery = null;

  /// The prepared notification, `null` for a refusal.
  final _Delivery? delivery;

  /// The result the caller returns after the delivery.
  final AisetWriteResult result;
}

/// The data a delivered notification is made of: the snapshot before
/// the commit, the committed snapshot after it, and the change
/// event. All three are the COMMITTED state — the active-revision
/// bookkeeping already ran inside the gate — so a
/// listener that reads the document during delivery observes the new
/// revision.
final class _Delivery {
  const _Delivery({
    required this.previous,
    required this.next,
    required this.event,
  });

  /// The snapshot the write replaced.
  final AisetSnapshot previous;

  /// The snapshot the commit stored.
  final AisetSnapshot next;

  /// The event delivered to subscriptions and observers.
  final ChangeEvent event;
}

/// [_authorized] as the seam for a snapshot built OUTSIDE this
/// library — the bootstrap's reported snapshots: the
/// last-known-good fallback (finding R2-03: the recovered fallback is
/// document DATA and was handed over unprojected) and the
/// `startedEmpty` placeholder (finding R2-03b, the same class).
///
/// It is deliberately NOT a member of [AisetService] and is NOT
/// re-exported by `aiset_core.dart`: only a library that imports the
/// pipeline library directly (today `bootstrap.dart`, exactly like its
/// existing use of [AisetService.registrationOf]) can see it, so the
/// package's product API gains no new method. It carries
/// no policy of its own: it forwards to the ONE projection every other
/// snapshot surface goes through, so a fourth surface cannot answer what
/// [AisetService.load] refuses. It takes the CALLER's principal and must
/// not be used to project a snapshot for someone else.
AisetSnapshot authorizeSnapshotFor(
  AisetService service,
  AisetSnapshot snapshot,
  Principal principal,
) =>
    service._authorized(snapshot, principal);
