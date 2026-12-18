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
  ///
  /// [audit] is the host's audit sink. [onAuditSinkFailure] is the optional
  /// value-free diagnostic of `proposal_1.md` item 3: it is invoked with the
  /// event name and the raw exception when [audit] throws, and never with
  /// the dropped payload. It sees ONLY failures of [audit] itself — a host
  /// callback that throws reports its own failure through the audit
  /// sink (`callback_failed`), as before.
  AisetService({
    this.limits = Limits.defaultProfile,
    this.callbackTimeout = const Duration(seconds: 30),
    AuditSink? audit,
    AuditSinkFailureListener? onAuditSinkFailure,
  })  : _auditSink = audit,
        _auditSinkFailure = onAuditSinkFailure;

  /// The resource limits of every validation this service
  /// performs (`SPEC.md` amendment 26).
  final Limits limits;

  /// The bound on every host callback. A null value bounds nothing and is
  /// only correct in a test.
  final Duration? callbackTimeout;

  final AuditSink? _auditSink;
  final AuditSinkFailureListener? _auditSinkFailure;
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

  /// The source text of [documentId]'s descriptor
  /// (`SPEC.md` amendment 14's "raw descriptor view", the
  /// `settings_descriptor_raw` binding of T-64).
  ///
  /// The text is the exact [AisetDocumentRegistration.descriptorSource] the
  /// host registered, not a re-encode of the compiled descriptor. A
  /// descriptor is metadata — it declares titles, defaults and pointers and
  /// holds no configured value, so no SEC-01 projection applies to
  /// it. [principal] must hold [AisetPermission.descriptorRaw] — the
  /// permission was declared unenforced until this surface landed — and the
  /// call throws the same `FORBIDDEN` as every other denied permission
  /// and `NOT_FOUND` for an unregistered id.
  String descriptorSourceOf(String documentId, {required Principal principal}) {
    final registration = registrationOf(documentId);
    _require(principal, AisetPermission.descriptorRaw);
    // Gated explicitly because this is one of the two
    // public surfaces that read the registration's descriptor WITHOUT
    // [_reload]: for an opaque document the text returned here would
    // be the placeholder, which is metadata
    // about a schema that does not exist — honest hosts
    // are refused, not misinformed (A-P6).
    if (registration.opaque) _refuseOpaque(registration);
    return registration.descriptorSource;
  }

  /// The compiled descriptor of [documentId].
  ///
  /// For an opaque document this answers the placeholder
  /// descriptor of [kOpaquePlaceholderDescriptor], and
  /// nothing else on the opaque path consults it
  /// (`spec_aiset_extensions.md` A-P6: the body has no
  /// schema). Unlike [descriptorSourceOf] this is NOT
  /// refused: the compiled descriptor is the registration's own
  /// metadata, its revision is echoed by every write
  /// result, and a host inspecting a registration needs to see what it
  /// holds.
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
    final registration = registrationOf(documentId);
    _require(principal, AisetPermission.readEffective);
    // Gated explicitly: this is the other public surface that reads
    // the registration's descriptor WITHOUT [_reload]. The
    // secret filter below asks the DESCRIPTOR about a
    // changed path, and an opaque document's descriptor is the
    // placeholder: it declares nothing, so it would
    // answer "not secret" for every path and
    // silently promise a projection this document cannot
    // have. A path list is meaningless for a byte blob in any
    // case (A-P6).
    if (registration.opaque) _refuseOpaque(registration);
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
  /// such as an undeclared key — the parent's governance (the one
  /// `key_pattern` predicate of D-1; `SPEC.md` §5).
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
    // The ONE choke point of every parse-implying read of this
    // service (load, reread, get, getTree, applyOperations,
    // validateOperations, setValue, validateValue, validateDocumentSource,
    // importDocument, exportDocument, doctor, confirmApplied,
    // revisionPair all reach the store through here), so refusing an
    // opaque document here refuses the whole family at once and no
    // new surface can quietly forget to (`spec_aiset_extensions.md`
    // A-P6: the bytes are never parsed). `descriptorSourceOf`,
    // `subscribe` and `loadLkg` read the registration without coming here and
    // gate explicitly. The ENGINE is the backstop behind this
    // choke point: `candidate.dart`'s `buildCandidate`,
    // `_resolveAndValidate` and `validateResolved` refuse an opaque
    // registration at their own head, so a caller that reaches
    // those public entry points without this service cannot parse one
    // either.
    if (registration.opaque) _refuseOpaque(registration);
    return _adoptRead(registration, await registration.storage.read());
  }

  /// The A-P6 refusal of a parse-implying surface: an
  /// opaque document has no tree to parse, no schema to
  /// validate against and no source to hand out, so the
  /// answer is a loud `UNSUPPORTED_CAPABILITY` and never a
  /// partial check presented as one.
  ///
  /// The refusal text itself is the top-level
  /// [_refuseOpaqueRegistration] of this library, shared verbatim with the
  /// engine's own head-guards in `candidate.dart`: one
  /// message, one code, no drift between the service surface and
  /// the engine backstop.
  Never _refuseOpaque(AisetDocumentRegistration registration) =>
      _refuseOpaqueRegistration(registration);

  /// The byte port of [registration], or a loud refusal.
  ///
  /// An opaque registration whose adapter does not implement
  /// [AisetOpaqueStorage] — or declares
  /// [AisetStorageCapabilities.supportsOpaque] false, i.e. advertises a
  /// port it has not implemented — is a configuration error the
  /// caller must see. It is NEVER routed through the text port:
  /// decoding a vault blob to hand it out as text would be exactly
  /// the parse A-P6 forbids, and it would fail on any byte
  /// sequence that is not UTF-8.
  AisetOpaqueStorage _opaqueStorageOf(AisetDocumentRegistration registration) {
    final candidate = registration.storage;
    if (candidate is! AisetOpaqueStorage) {
      throw AisetFailure(
        AisetErrorCode.unsupportedCapability,
        'Document \'${registration.documentId}\' is registered opaque but its '
            'storage adapter offers no byte port',
        detail: 'the adapter must implement AisetOpaqueStorage and declare '
            'supportsOpaque: true; the text port is never a fallback for an '
            'opaque document',
      );
    }
    // The `is` above already proved this; the explicit cast is
    // what Dart's flow analysis needs for a static `AisetStorage`
    // that also implements a second interface.
    final storage = candidate as AisetOpaqueStorage;
    if (!storage.capabilities.supportsOpaque) {
      // The adapter implements the port but does not declare
      // it: the capability is the truth the pipeline is allowed
      // to use, so an undeclared port is refused rather than quietly
      // used (`SPEC.md` amendment 11).
      throw AisetFailure(
        AisetErrorCode.unsupportedCapability,
        'Document \'${registration.documentId}\' is registered opaque but its '
            'adapter declares supportsOpaque: false',
        detail: 'a capability an adapter does not declare is never used anyway '
            '(`SPEC.md` amendment 11)',
      );
    }
    return storage;
  }

  // -- the opaque port of A-P6 --------------------------------------------------

  /// The stored bytes of the opaque document [documentId], verbatim
  /// (`spec_aiset_extensions.md` A-P6).
  ///
  /// The whole contract is that nothing is interpreted: no decode,
  /// no parse, no validation, no secret projection. The bytes are the
  /// SOURCE surface, which is why [principal] needs
  /// [AisetPermission.readSource] and not `readEffective` —
  /// [load] answers `readEffective` because it hands over the
  /// parsed, resolved, permission-projected tree, and an opaque
  /// document has no such view. The revision is the
  /// `sha256:` of exactly these bytes, the same token the text
  /// port uses, so one client-side CAS loop serves both.
  ///
  /// Throws `FORBIDDEN` without the permission,
  /// `NOT_FOUND` for an unregistered id, `UNSUPPORTED_CAPABILITY` for a
  /// non-opaque registration or an adapter without the byte
  /// port, and whatever the adapter reports for an absent or
  /// unreachable document (`NOT_FOUND`, `STORAGE_ERROR`,
  /// `PAYLOAD_TOO_LARGE`).
  Future<AisetOpaqueDocument> readOpaque(
    String documentId, {
    required Principal principal,
  }) async {
    final registration = registrationOf(documentId);
    _require(principal, AisetPermission.readSource);
    if (!registration.opaque) {
      throw AisetFailure(
        AisetErrorCode.badRequest,
        'Document \'$documentId\' is not registered opaque',
        detail: 'read it with load, or register it with opaque: true; '
            'reading a text document through the byte port would '
            'hand out bytes the pipeline never agreed to store unparsed',
      );
    }
    return _opaqueStorageOf(registration).readBytes();
  }

  /// Replaces the whole byte blob of the opaque document
  /// [documentId] if its stored revision is still [expectedRevision]
  /// (`spec_aiset_extensions.md` A-P6).
  ///
  /// The bytes are stored byte-for-byte: the engine adds no codec, no
  /// reformat, no comment preservation, and no descriptor validation —
  /// there is no schema here, and claiming a
  /// whole-blob write had been "validated" would be exactly the partial
  /// check A-P6 forbids. The one limit the
  /// engine does enforce is [Limits.maxFileSize], in the adapter.
  ///
  /// [principal] needs [AisetPermission.write]: this is a durable
  /// replacement of the document, the same act
  /// [applyOperations] gates on `write` outside a dry run. A
  /// whole-blob write is the ONLY write an opaque document
  /// has; the initial create is the host's own
  /// [AisetOpaqueStorage.createIfAbsentBytes] on the adapter, which the
  /// service does not wrap in P2.
  ///
  /// Outcomes come from the port: [AisetCommitStatus.committed],
  /// [AisetCommitStatus.revisionConflict] (nothing written, the
  /// current revision reported), [AisetCommitStatus.rejected]
  /// (over the limit or a blank expectation) and
  /// [AisetCommitStatus.uncertain]. Throws `FORBIDDEN`, `NOT_FOUND`,
  /// or `UNSUPPORTED_CAPABILITY` as [readOpaque] does.
  Future<AisetCommitResult> writeOpaque(
    String documentId, {
    required List<int> bytes,
    required String expectedRevision,
    required Principal principal,
  }) async {
    final registration = registrationOf(documentId);
    _require(principal, AisetPermission.write);
    if (!registration.opaque) {
      throw AisetFailure(
        AisetErrorCode.badRequest,
        'Document \'$documentId\' is not registered opaque',
        detail: 'write it with applyOperations, or register it with '
            'opaque: true; a text document must never be replaced behind the '
            'pipeline that preserves it',
      );
    }
    final storage = _opaqueStorageOf(registration);
    final result =
        await storage.compareAndSwapBytes(expectedRevision: expectedRevision, bytes: bytes);
    // Audited AFTER the attempt, the way `operations` reports a
    // commit: the payload carries the outcome and the byte COUNT, never
    // the bytes or any configured value (SEC-02, amendment 36).
    _audit('opaque_write', {
      'document': documentId,
      'principal': principal.id,
      'status': result.status.label,
      'bytes': bytes.length,
      if (result.revision != null) 'revision': result.revision,
    });
    return result;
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

  /// The authorized subtree snapshot for an editor or a remote tree
  /// client: `AisetService.getTree` (`SPEC.md` amendment 14's mandatory
  /// operation; the §4e design A1/A2, slice V1; acceptance UI-02 +
  /// SEC-01).
  ///
  /// The caller-error order is the one every read surface keeps (as
  /// [loadLkg] documents): an unregistered id is the `NOT_FOUND`
  /// [registrationOf] throws FIRST, then the view's
  /// permission — [AisetPermission.readSource] for the source
  /// view, [AisetPermission.readEffective] for the effective view
  /// (the baseline's `service.tree` gate, `service.py:729`) — is the
  /// `FORBIDDEN` [_require] throws. An unknown or undeclared [path] is
  /// the `NOT_FOUND` the same `get` surface already throws for
  /// the same words (the `Path ... is not declared by the descriptor`
  /// message, design A2's error family).
  ///
  /// The snapshot is the SAME state [load] reads and caches —
  /// the service's cached state or one `_reload`, never a second
  /// snapshot path — and [path] addresses the fragment to
  /// return; the empty string is the whole document. The
  /// per-fragment secret posture is DENIED-not-redacted, decided by
  /// the ONE [_governingNode] resolution `_authorized` and [get] ask, with
  /// the design A2's corrected strip of the secret's descriptor
  /// metadata (see `get_tree.dart`); a missing `readSecret` is
  /// the ONLY partial denial and never a caller-level
  /// refusal.
  ///
  /// Read-only: nothing is committed, no state is adopted, and
  /// the returned fragment carries the revision of the state it
  /// was built from (design A6/TREE-01's "revision-consistent").
  Future<AisetTreeNode> getTree(
    String documentId, {
    required Principal principal,
    String path = '',
    AisetTreeView view = AisetTreeView.source,
  }) async {
    final registration = registrationOf(documentId);
    _require(principal, view == AisetTreeView.source
        ? AisetPermission.readSource
        : AisetPermission.readEffective);
    final node = registration.descriptor.nodeAt(path);
    if (node == null && path.isNotEmpty) {
      throw AisetFailure(
          AisetErrorCode.notFound, 'Path \'$path\' is not declared by the descriptor');
    }
    final state = _states[documentId] ?? await _reload(documentId);
    return _buildTreeFragment(
      descriptor: registration.descriptor,
      snapshot: state,
      authorized: _authorized(state, principal),
      principal: principal,
      path: path,
      view: view,
      governingNode: (pointer) => _governingNode(registration.descriptor, pointer),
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

  /// Validates a staged operation batch without writing it — the named
  /// surface of the mandatory-operations list (`SPEC.md` amendment 14),
  /// implemented as [applyOperations] with `dryRun: true` and nothing more.
  ///
  /// The delegation is the whole method, and it is deliberate: the
  /// amendment fixes the NAME and the SEMANTICS, not a second validation
  /// engine, so one pipeline decides validity and cannot
  /// drift from the other. [principal] therefore needs
  /// [AisetPermission.validate] and NOT [AisetPermission.write] — the dry-run
  /// branch of [applyOperations] gates on `validate` — and the
  /// answer is the same [AisetWriteResult] shape with [AisetWriteResult.stored]
  /// false. Like a dry run it REPORTS an invalid batch instead of refusing it
  /// (`SPEC.md` amendment 8, see the note in [applyOperations]): the
  /// candidate is still produced so [AisetWriteResult.candidateText] shows
  /// what the batch would write, while
  /// [AisetWriteResult.issues] names every violation.
  ///
  /// Nothing is committed, no probe runs, no listener is notified and
  /// the stored source stays byte-identical. As in a dry run, an operation
  /// that is illegal for this principal (an edit under a `secret`
  /// node without [AisetPermission.editSecret]) IS refused:
  /// authorization stops the batch before the candidate is built.
  Future<AisetWriteResult> validateOperations(
    String documentId,
    List<AisetOperation> operations, {
    required RevisionPair expected,
    required Principal principal,
  }) =>
      applyOperations(
        documentId,
        operations,
        expected: expected,
        principal: principal,
        dryRun: true,
      );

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

  /// Imports the external [sourceText] as the new content of
  /// [documentId] (`SPEC.md` amendment 12, `SPEC_.md` amendment 49 §49.5; IO-03, IO-04).
  ///
  /// ## The two §12 actions: [ImportMode.merge] and [ImportMode.replaceDocument]
  ///
  /// [mode] is amendment 12's distinction between the two import actions,
  /// and it is explicit because §12 forbids mixing them without indication:
  ///
  /// * [ImportMode.merge] (the default, exactly what this call has always
  ///   done) combines the two stored trees by the amendment-49 Layer-1 [merge],
  ///   renders the merged tree to fresh candidate JSON5, and stores that.
  ///   A key the incoming file omits is RETAINED. [preference], [arrayMode],
  ///   [loadPreference] and [preserveLocalSecrets] decide the collisions
  ///   (§49.5: `loaded` puts the stored document in the `base` role and layers
  ///   the incoming file on it as the `update`; `existing` inverts the two;
  ///   [preference] and [arrayMode] are passed to [merge] unchanged and
  ///   only `loadPreference` says which input they decide about).
  /// * [ImportMode.replaceDocument] is §12's whole-document replacement: the
  ///   validated INCOMING text is the candidate and is stored VERBATIM, so the
  ///   imported file's comments, placeholders and CRLF survive instead of being
  ///   re-rendered away, and a key the incoming file omits is
  ///   genuinely REMOVED. Because the replacement is not a merge, the four
  ///   merge options are NOT consulted — §12: "§49's array modes and secret pass
  ///   apply only to merged imports, never to whole-document
  ///   replacement" — and [preference], [arrayMode], [loadPreference]
  ///   and [preserveLocalSecrets] keep their declared meaning for a merged
  ///   import and nothing else.
  ///
  /// Both modes run the SAME permission checks, the same secret-write gate,
  /// the same `read_only` boundary gate, the same IO-04 re-validation and the
  /// same revision-checked [_commit] under the one write gate — the mode changes
  /// WHAT the candidate is, never HOW it is guarded.
  ///
  /// The ONE deliberate asymmetry is the host pre-commit probe, and it is
  /// about BACKWARD COMPATIBILITY, not about a weaker check.
  /// DECISION(import-probe-parity): `applyOperations` runs `_runProbes`
  /// between its validate/preserve stages and the commit gate. This
  /// import runs the SAME `_runProbes` for
  /// [ImportMode.replaceDocument] — `proposal_1.md` item 1 asks the
  /// replacement to use "the same permission, probe and CAS checks", and
  /// finding R-P1-02 closed the gap where this mode used to skip the
  /// probe. MERGE (`ImportMode.merge`) still runs NO probe, and the
  /// reason is narrow: the shipped slice-4a merge import never ran one,
  /// so starting one now would change what an EXISTING
  /// headless merge caller stores (a candidate that saved before would
  /// now be vetoed). That is a behavior change to the shipped mode and
  /// outside item 1's scope; it is NOT a claim that a merge
  /// candidate should evade a host veto on the merits. Extending the
  /// probe to merge is a §12-level product decision and is flagged
  /// rather than made here. The new replacement mode has zero existing
  /// callers, so running the probe on it costs no backward compatibility.
  ///
  ///
  /// ## The review binding (`proposal_1.md` item 1)
  ///
  /// A DRY RUN returns the [AisetImportReview] its candidate was actually
  /// computed against: the base revision pair it read, the digest of
  /// the incoming text, the digest of the exact candidate bytes, and the mode and
  /// options it consulted. A CONFIRMED import REQUIRES that token as
  /// [review], and the conditional write is driven by [AisetImportReview.base] —
  /// the revision the USER reviewed — and never by the revision this call
  /// happens to read. So an edit that lands between the preview and the
  /// confirmation makes the store answer `REVISION_CONFLICT`,
  /// NOTHING is written, and the caller has to start a NEW review; the stale
  /// confirmation is never retried automatically and the reviewed
  /// candidate is never silently re-based on the new base.
  /// [review] is absent (null) for a confirmed import on a
  /// pre-token call path, and the pipeline answers the established
  /// `REVISION_REQUIRED` for a confirmation without it (amendment 8:
  /// an absent pair is a missing precondition, not a conflict).
  ///
  /// The pipeline is otherwise the established one and adds nothing to it: the
  /// incoming text is validated with [validateDocumentSource], the candidate is
  /// re-validated with the same check the commit runs, and the write goes through
  /// [_commit] — so revision/CAS, the recheck, uncertain-commit handling, the
  /// audit and the notify-gate ordering (DECISION(notify-gate)) are the
  /// existing ones and not a second regime.
  ///
  /// IO-04: nothing is stored unless the merge result itself validates.
  /// A failing incoming source, a merge whose result the descriptor rejects, and a
  /// refused commit each answer with the [AisetImportResult.failure] of the stage that
  /// stopped and leave the source byte-for-byte unchanged. An unknown [documentId]
  /// is answered as a `NOT_FOUND` result, so the exception the read surfaces throw
  /// never crosses this boundary.
  ///
  /// The candidate is the stored text a write would put down, projected for
  /// [principal] by the one SEC-01 filter; a diff and result never carry a
  /// configured value, only pointers.
  ///
  /// ## Layer 2: secret preservation (`preserveLocalSecrets`)
  ///
  /// With `preserveLocalSecrets: false` (the default) the merge runs
  /// Layer 1 only, exactly as slice 4a shipped it; every existing acceptance,
  /// fixture and default reproduces today's tree byte-for-byte (§49.5).
  ///
  /// With `preserveLocalSecrets: true` the amendment-49 Layer-2 pass
  /// (`SPEC_.md` 49 §49.4) runs AFTER the Layer-1 merge and BEFORE the candidate is
  /// rendered, re-validated and committed: an existing LOCAL secret is
  /// never overwritten or deleted by the import — an
  /// `update`-wins overwrite of a secret node is undone, a secret subtree is
  /// preserved whole (no deep-merge into it) — while a secret present only in the
  /// imported document (local has none there) IS imported and stored. A secret
  /// inside an array element is re-asserted element-wise through
  /// the §49.3 identity union, closing the amendment-45 hole the IO-07
  /// (secret) and MRG-06 (array) cases name. See `_preserveLocalSecrets`.
  ///
  /// Permission contract. The import WRITE needs only
  /// [AisetPermission.write] (dry run: [AisetPermission.validate]) and commits
  /// through the same gate slice 4a shipped. On top of it, a real
  /// commit that WRITES a secret needs
  /// [AisetPermission.editSecret], exactly as a staged write does
  /// (amendment 12's "secret boundaries are checked on import";
  /// finding F-4C-01, closed here). What counts as a secret write is
  /// decided on the MERGED candidate against the stored tree by
  /// [_firstSecretWrite]: a value overwrite, a fresh secret the local
  /// document does not have, or a changed secret subtree. An import that
  /// merely OMITS a secret is not a write (amendment 45) and is
  /// never refused; a `preserveLocalSecrets: true`
  /// import whose secret overwrites the pass unded holds no secret
  /// change either, so the gate does not fire on it — which is only
  /// observable because the check runs AFTER Layer 2. A
  /// refusal is the established `SECRET_ACCESS_DENIED` value,
  /// pointer-only, and stores nothing; a `dryRun` preview is not a
  /// commit and is not gated. But preservation has to READ the local
  /// secret to keep it, so `preserveLocalSecrets: true` REQUIRES
  /// [AisetPermission.readSecret]: a principal that cannot read a secret
  /// cannot ask the service to read it on its behalf, and silently
  /// preserving a value the caller may not even see would be a hidden behavior.
  /// Requesting the pass without `readSecret` is refused with the established
  /// `FORBIDDEN` value (pointer-only, never a secret byte), stored
  /// untouched. Preservation is never silently downgraded to a plain merge.
  ///
  /// ## The optional import policies ([unknownNodes], [fillMissing])
  ///
  /// `SPEC_.md` "Optional import policy: undeclared keys may be dropped or
  /// kept by host choice" and "… host map fills missing required and defaulted
  /// nodes" (`proposal_2.md` P1). Both are OPTIONAL and both DEFAULT to the
  /// shipped behavior: with neither parameter passed this call is
  /// byte-identical to the call it always was, including the refusal set,
  /// the stored bytes and the [AisetImportResult] shape (the four new
  /// pointer lists are simply empty).
  ///
  /// [unknownNodes] decides what happens to a node the registered descriptor does
  /// not declare. [ImportUnknownNodes.reject] (the default) is the shipped
  /// strict refusal. [ImportUnknownNodes.drop] removes each undeclared subtree
  /// before the candidate is built: a whole-document replacement splices it
  /// out of the incoming bytes with `applyRemove`, so the comments and layout of
  /// every remaining line survive, and a merged import filters the merged
  /// tree, because only a tree-level filter also reaches the stored side of
  /// the candidate. [ImportUnknownNodes.keep] stores the undeclared nodes; only the
  /// `undeclared_field`/`undeclared_path` issues leave the candidate failure
  /// set, every other rule still refuses. A kept key is the state an
  /// externally edited file already produces: a LATER ordinary [applyOperations]
  /// commit refuses on it until it is dropped (Doctor's `drop_unknown`) or
  /// declared. The relaxation belongs to this reviewed import, not to the
  /// document.
  ///
  /// [fillMissing] is a host map of JSON Pointer (canonical operation-path form)
  /// to JSON5 value text, and its presence also switches on the declared-default
  /// pass. A pointer the map names fills a declared node the candidate would
  /// otherwise omit; the map OVERRIDES the node's declared
  /// `default` at that pointer. For a pointer the map does not name, the
  /// declared `default` of the omitted node is materialized. A node with
  /// neither a host entry nor a declared default stays missing, and a
  /// required one is then refused by the strict candidate check exactly as
  /// today. Only a node whose PARENT OBJECT exists in that candidate is
  /// filled — the fill is not recursive tree-building — and an array INDEX
  /// is not a fillable node.
  ///
  /// "The candidate" is the tree a fill answers "is this node
  /// missing?" against, and that depends on the mode: a whole-document
  /// replacement's candidate IS the (post-drop) incoming source, so a
  /// replacement fills the incoming text directly; a merge's candidate is
  /// the re-encoded merged tree, so a merged import plans and applies its
  /// fill against THAT tree, after the drop has cleaned it. This is what
  /// makes a merged fill honest: the merge, and not the policy, decides
  /// whether a write survives a collision, so a map entry for a node the
  /// merged candidate already holds is refused rather than reported as
  /// filled while the stored value stays untouched, and a node both sides
  /// hold is never overwritten (F-P2-01).
  ///
  /// Both parameters share the rule that a fill never writes
  /// through a §12 boundary: a target whose declaration says
  /// `read_only` or `const` is refused `FORBIDDEN` with a pointer-only detail,
  /// and a `secret` target needs [AisetPermission.editSecret] exactly as an
  /// ordinary secret write does (`SECRET_ACCESS_DENIED` otherwise). A host
  /// pointer that is not a valid JSON Pointer, does not address a
  /// declared node, already has a value in the candidate, or
  /// has no parent object is a `BAD_REQUEST`. Every one of those checks runs
  /// BEFORE the first fill is written, so a refused policy
  /// leaves the incoming text byte-identical and stores nothing, and no check
  /// echoes a configured value (SEC-01).
  ///
  /// The policy participates in the review binding: the token a preview answers
  /// with carries [AisetImportReview.policyDigest] (see
  /// [AisetImportPolicyDigest]), which binds the fill map's CONTENT and its
  /// PRESENCE, so a confirmation under a different policy — including one
  /// that omits a map the preview reviewed with `{}`, and the reverse — is
  /// refused `BAD_REQUEST` with nothing written. A `dryRun` preview reports the prospective
  /// [AisetImportResult.droppedUndeclared]/[AisetImportResult.keptUndeclared]/
  /// [AisetImportResult.filledFromHost]/[AisetImportResult.filledFromDefault]
  /// lists so a host UI can show what the policy would do, and still writes
  /// nothing. All four lists are pointers only, never values.
  ///
  /// UI obligation (amendment 12 / §49.4 last bullet). The pass
  /// changes WHAT gets stored, so the eventual import UI (slice 4g) MUST
  /// display the active `(arrayMode, preserveLocalSecrets)` combination on the
  /// confirmation the user accepts — a user must never be told a
  /// merged import preserved secrets when the flag was off. No UI is
  /// built here.
  Future<AisetImportResult> importDocument(
    String documentId,
    String sourceText, {
    required Principal principal,
    ImportMode mode = ImportMode.merge,
    MergePreference preference = MergePreference.base,
    ArrayMergeMode arrayMode = ArrayMergeMode.replace,
    LoadPreference loadPreference = LoadPreference.loaded,
    bool preserveLocalSecrets = false,
    ImportUnknownNodes unknownNodes = ImportUnknownNodes.reject,
    Map<String, String>? fillMissing,
    bool dryRun = false,
    AisetImportReview? review,
  }) async {
    final policyDigest = AisetImportPolicyDigest.of(
        unknownNodes: unknownNodes, fillMissing: fillMissing);
    final AisetDocumentRegistration registration;
    try {
      registration = registrationOf(documentId);
    } on AisetFailure catch (error) {
      // An unregistered id is a caller error the read surfaces throw; the
      // Import answer is the failure value instead.
      return AisetImportResult(
          document: documentId,
          validation: null,
          stored: false,
          diff: AisetImportDiff.empty,
          failure: error);
    }
    // -- authorize: validate for a preview, write for a commit -----
    final permission = dryRun ? AisetPermission.validate : AisetPermission.write;
    if (!principal.has(permission)) {
      return _importRefused(registration,
          AisetFailure(AisetErrorCode.forbidden, 'Principal lacks the $permission permission'));
    }
    if (mode == ImportMode.replaceDocument && preserveLocalSecrets) {
      // Finding S-P1-06: the flag is silently IGNORED by a
      // replacement, which lets a caller believe it preserved local
      // secrets when the mode never consults the option at all.
      // §12: "§49's array modes and secret pass apply only to merged imports,
      // NEVER to whole-document replacement", so requesting the pass with a
      // replacement is a nonsensical parameter combination, not a permission
      // question: `BAD_REQUEST`, not `FORBIDDEN`. Refusing is the
      // minimal honest fix — the alternative, honouring the flag by
      // re-asserting local secrets into the incoming document, would invent a
      // THIRD import behavior (a merge-preservation pass over a
      // verbatim replacement) that §12 rules out.
      //
      // This is a NEW refusal and breaks nobody: `mode` is new and
      // `ImportMode.replaceDocument` had zero existing callers, so no
      // shipped call ever passed this pair.
      return _importRefused(
        registration,
        AisetFailure(
            AisetErrorCode.badRequest,
            '`preserveLocalSecrets` is a merge option and is not consulted by '
                'a whole-document replacement (${ImportMode.replaceDocument.label}): '
                'SPEC.md §12 restricts the §49 secret pass to merged imports. Drop the '
                'flag for a replacement, or import with ${ImportMode.merge.label} to '
                'preserve local secrets'),
      );
    }
    if (preserveLocalSecrets && !principal.has(AisetPermission.readSecret)) {
      // Layer 2 reads the local secret to preserve it; a principal that
      // may not read a secret may not ask for that read (§49.4's
      // permission model). The refusal is the established Import value:
      // pointer-free, value-free, nothing stored.
      return _importRefused(
        registration,
        AisetFailure(
            AisetErrorCode.forbidden,
            'Preserving local secrets requires the ${AisetPermission.readSecret} permission'),
      );
    }

    // -- parse + validate the incoming source (the existing primitive) -------
    // The validation stage is not a separate permission of the
    // write path — `applyOperations` validates a batch a caller may
    // commit without holding `validate` — so the reused
    // primitive runs on a principal with that one permission
    // added. Nothing else about [principal] changes.
    final validator = principal.has(AisetPermission.validate)
        ? principal
        : principal.withPermissions({AisetPermission.validate});
    final validation = await validateDocumentSource(documentId, sourceText, principal: validator);
    if (!validation.valid &&
        !_incomingErrorsArePolicyCovered(
          validation.issues,
          unknownNodes: unknownNodes,
          fillMissing: fillMissing,
        )) {
      // With neither policy in effect this is the shipped refusal, on the
      // shipped failure value. A policy call gets here only when
      // EVERY error issue is one the policy is defined to
      // act on: an undeclared key for `drop`/`keep`, a missing
      // `required` node for a fill map. Any other error still
      // refuses, and the fill/undeclared waiver is not a
      // blanket pass: the strict candidate check the pipeline runs
      // after the policy applied is what accepts the result.
      return _importRefused(
        registration,
        AisetFailure(
          AisetErrorCode.validationError,
          'The imported source does not validate against the descriptor',
          issues: [
            for (final issue in validation.issues)
              if (issue.severity == AisetSeverity.error) issue,
          ],
        ),
        validation: validation,
      );
    }

    // -- candidate: the two §12 actions ---------------------------------------
    final state = _states[documentId] ?? await _reload(documentId);
    final layers = registration.layersRevision;
    final resolver = computeResolverRevision(registration.resolver);
    final registry = registryRevisionOf(registration);
    // The review this call is bound to. A CONFIRMATION replays the
    // token its own preview answered with, and the pair it reviewed is
    // the pair the conditional write below has to expect — never the pair
    // this call happens to read. A preview, and a confirmation that presents
    // no token at all (a one-shot import that reviews the state it
    // reads in the same call), binds to [reviewedPair].
    final reviewedPair = RevisionPair(
      source: state.sourceRevision,
      descriptor: state.descriptorRevision,
    );
    final incomingRevision = sourceRevisionOfText(sourceText);
    if (review != null && !dryRun) {
      // What the confirmation replays against the review:
      // the INPUT file and the MODE and OPTIONS it was reviewed with.
      // The base pair is deliberately NOT checked here —
      // a moved base is the pipeline's own `REVISION_CONFLICT`
      // rung (the existing `_checkPair` inside the commit below),
      // which is what §12 asks a stale review to produce, not a
      // caller-error code.
      //
      // `!dryRun` is deliberate and NOT an oversight to "fix":
      // a preview ISSUES the review token, so it has no
      // reviewed policy/input pair to be bound to. The token a
      // preview answers with carries this call's [policyDigest], so
      // the binding is enforced where it can bite — at the
      // confirmation, which is the only call that writes. Running
      // the mismatch check for a preview would compare a
      // fresh token against itself, or refuse a legitimate
      // re-preview that replays an earlier token with `dryRun: true`.
      final mismatch = _importReviewMismatch(
        presented: review,
        mode: mode,
        preference: preference,
        arrayMode: arrayMode,
        loadPreference: loadPreference,
        preserveLocalSecrets: preserveLocalSecrets,
        incomingRevision: incomingRevision,
        policyDigest: policyDigest,
      );
      if (mismatch != null) {
        return _importRefused(registration, mismatch,
            validation: validation, review: review);
      }
    }
    final Object? storedTree;
    Object? incomingTree;
    try {
      storedTree = Json5Document(state.sourceText, origin: documentId).storedValue();
      incomingTree = Json5Document(sourceText, origin: documentId).storedValue();
    } on Json5SourceException catch (error) {
      return _importRefused(
        registration,
        AisetFailure(AisetErrorCode.parseError, error.message,
            issues: [AisetIssue(rule: 'parse', path: '', message: error.message)]),
        validation: validation,
      );
    }
    // -- the optional import policies (`SPEC_.md`, `proposal_2.md` P1) -------
    // The undeclared-node policy and the host fill policy, applied to the
    // INCOMING text before the candidate is constructed. The whole
    // section is skipped when the caller passed neither parameter, which
    // is what makes the default path identical to the shipped pipeline; the
    // digest above is null for exactly that combination.
    var policySourceText = sourceText;
    final _ImportPolicyOutcome policy;
    if (!_ImportPolicyRun.inactive(unknownNodes, fillMissing)) {
      final stepped = _ImportPolicyRun(
        documentId: documentId,
        descriptor: registration.descriptor,
        sourceText: sourceText,
        mode: mode,
        unknownNodes: unknownNodes,
        fillMissing: fillMissing,
        incomingUndeclared: validation.issues,
        principal: principal,
      ).run();
      if (stepped.failure != null) {
        // Every policy refusal happens BEFORE any candidate is written and
        // before the gates below: nothing is stored and the audit record is
        // the standard `_importRefused` one.
        return _importRefused(registration, stepped.failure!, validation: validation);
      }
      policy = stepped.outcome;
      if (policy.modifiedSourceText != null) {
        policySourceText = policy.modifiedSourceText!;
        // The modified text is what the rest of the pipeline
        // works on: re-parse it so the merge input, the candidate
        // and the diff all see the post-policy incoming tree. A
        // source that parsed before and does not parse now is
        // impossible for a CST splice (the engine returns
        // text it can re-read), but it is refused rather than
        // assumed.
        try {
          incomingTree = Json5Document(policySourceText, origin: documentId).storedValue();
        } on Json5SourceException catch (error) {
          return _importRefused(
            registration,
            AisetFailure(AisetErrorCode.parseError, error.message,
                issues: [AisetIssue(rule: 'parse', path: '', message: error.message)]),
            validation: validation,
          );
        }
      }
    } else {
      policy = const _ImportPolicyOutcome.untouched();
    }
    Object? candidateTree;
    String candidateText;
    if (mode == ImportMode.replaceDocument) {
      // §12 whole-document replacement: the VALIDATED INCOMING
      // SOURCE is the candidate, verbatim. Nothing is merged and
      // nothing is re-rendered, so the imported file's comments,
      // placeholders, layout and CRLF survive (the §12 preservation
      // carve-out: when the whole source changes, the user sees that the
      // old file's comments are replaced by the imported file's), and a key
      // the incoming file omits is genuinely GONE rather than
      // retained. The merge options are not consulted here, and
      // they are not refused either: the mode says
      // they do not apply.
      candidateTree = incomingTree;
      // The policy-modified text when a drop or a fill changed the
      // incoming bytes, the caller's text otherwise: a
      // replacement is still stored VERBATIM, and the default
      // path (no policy) passes `sourceText` exactly as shipped.
      candidateText = policySourceText;
    } else {
      final Object? base;
      final Object? update;
      if (loadPreference == LoadPreference.loaded) {
        base = storedTree;
        update = incomingTree;
      } else {
        base = incomingTree;
        update = storedTree;
      }
      var merged = merge(base, update, preference: preference, arrayMode: arrayMode);
      if (preserveLocalSecrets) {
        // Layer 2 (`SPEC_.md` 49 §49.4): after Layer 1, re-assert the existing
        // local secrets into the merged tree. `storedTree` is the pre-import
        // local document (NOT the merge `base`, which `loadPreference:
        // existing` makes the incoming one); a secret the local document HAS
        // is kept whole, and a secret only the import brings in is preserved by
        // the pass untouched.
        merged = _preserveLocalSecrets(
          local: storedTree,
          merged: merged,
          governingNode: (pointer) => _governingNode(registration.descriptor, pointer),
        );
      }
      candidateTree = merged;
      candidateText = _encodeStoredTree(merged);
    }
    // -- the candidate half of the import policies (decision 4d/4f, F-P2-02) --
    // A merged candidate is re-encoded from its tree, so the drop policy
    // cleans the STORED side of the merged candidate here (under its own §12
    // boundary guard), the keep policy reports the undeclared pointers of
    // the CANDIDATE — which under a merge includes an undeclared key the
    // stored document already held — while relaxing only the two
    // undeclared-key rules of the candidate check, and a merged
    // import plans and applies its FILL here, against the merged
    // candidate, because only that tree says what the merge will store.
    // The step is skipped entirely for the default policy, which is what
    // leaves the shipped candidate validation and answer untouched.
    var keptUndeclared = const <String>[];
    var droppedFromCandidate = const <String>[];
    var filledFromHost = policy.filledFromHost;
    var filledFromDefault = policy.filledFromDefault;
    if (unknownNodes != ImportUnknownNodes.reject ||
        (mode == ImportMode.merge && fillMissing != null)) {
      final stepped = _applyCandidateImportPolicy(
        registration: registration,
        limits: limits,
        unknownNodes: unknownNodes,
        mode: mode,
        fillMissing: fillMissing,
        storedTree: storedTree,
        principal: principal,
        candidateTree: candidateTree,
        candidateText: candidateText,
      );
      if (stepped.failure != null) {
        // The refusal is the established family and the
        // standard pre-commit `_importRefused` shape: nothing is stored.
        return _importRefused(registration, stepped.failure!, validation: validation);
      }
      // The candidate the rest of the pipeline guards, revalidates,
      // diffs and commits is the policy's candidate.
      candidateTree = stepped.tree;
      candidateText = stepped.text;
      keptUndeclared = stepped.kept;
      droppedFromCandidate = stepped.dropped;
      // Exactly one side fills: a replacement's candidate IS the
      // incoming text the policy stage spliced, a
      // merge's is the candidate filtered here.
      filledFromHost = {...filledFromHost, ...stepped.filledFromHost}.toList()..sort();
      filledFromDefault = {...filledFromDefault, ...stepped.filledFromDefault}.toList()
        ..sort();
    }
    final droppedUndeclared =
        <String>{...policy.droppedFromIncoming, ...droppedFromCandidate}.toList()
          ..sort();
    // -- secret-write gate (closing F-4C-01) ---------
    // The candidate WRITES a secret only where it actually
    // differs from the stored one at a secret-governed pointer: an
    // overwrite, a fresh secret the local document does not have, or a
    // changed secret subtree. An OBJECT secret the incoming copy merely
    // omits is not a write (amendment 45: the merge never drops a
    // key), while an ARRAY replacement that drops a local secret element
    // is — both cases are decided by `_firstSecretWrite`.
    // Refusing AFTER the Layer-2 pass is deliberate and load-bearing:
    // a preserving import whose secret overwrites the pass undid
    // holds no secret change at this point and is correctly NOT refused
    // (§49.4); the one that really would store a different secret is.
    //
    // A whole-document REPLACEMENT needs the walk in the OTHER
    // direction as well. `_firstSecretWrite` descends the
    // CANDIDATE, which amendment 45 makes complete for a
    // merge — a merged result always keeps every local key, so an
    // omitted secret simply is not there to compare. A replacement
    // deletes what the incoming file omits, so an
    // omitted local secret is genuinely destroyed: without the extra
    // walk, this new mode would hand a principal who may NOT edit a
    // secret a way to wipe one, which every other write path
    // refuses (a staged `remove` and a merged import both
    // leave the secret standing). `_firstSecretDeletion` closes that
    // direction, so both modes enforce the same §12 secret boundary and
    // neither is weaker than the other. It runs ONLY for
    // replacement: the merge's answer is byte-for-byte unchanged.
    if (!dryRun && !principal.has(AisetPermission.editSecret)) {
      final secretWrite = _firstSecretWrite(
        local: storedTree,
        merged: candidateTree,
        governingNode: (pointer) => _governingNode(registration.descriptor, pointer),
      );
      final secretLoss = secretWrite ??
          (mode == ImportMode.replaceDocument
              ? _firstSecretDeletion(
                  local: storedTree,
                  candidate: candidateTree,
                  governingNode: (pointer) => _governingNode(registration.descriptor, pointer),
                )
              : null);
      if (secretLoss != null) {
        // The established FORBIDDEN-class answer of the secret family
        // (`authorization.dart`: SECRET_ACCESS_DENIED is about WHO asks,
        // so it is the code of the whole call and carries no
        // per-path issue). The detail names the outermost
        // pointer and nothing else — never a value — and nothing is
        // stored.
        return _importRefused(
          registration,
          AisetFailure(
            AisetErrorCode.secretAccessDenied,
            'The imported candidate alters a secret subtree and the principal lacks the '
                '${AisetPermission.editSecret} permission',
            detail: 'Path \'$secretLoss\' is a secret subtree',
          ),
          validation: validation,
        );
      }
    }
    // -- read_only boundary gate (closing R-P1-01) ----
    // `SPEC.md` §12 "Checked on import: … `read_only`, `const`, `secret`
    // boundaries" makes the read-only protection a WRITE rule an import
    // cannot slip past, exactly as `authorization.dart`'s `_authorizeWrite`
    // refuses a staged change to a stored `read_only` node with FORBIDDEN.
    // Until R-P1-01 the import path had NO analogue of that gate, so BOTH
    // modes could silently overwrite a `read_only` value, and the NEW
    // `replaceDocument` mode could additionally DELETE one — the mode that
    // genuinely removes what the incoming file omits turns omission into a real
    // write (§12 line 339-340).
    //
    // It runs on the FINAL candidate, exactly as the secret gate does:
    // the candidate is the tree that is about to be stored, so a
    // Layer-2 pass that undid one of its own changes, and a merge
    // that RETAINED an omitted key, are both correctly seen as writing
    // nothing. A principal cannot turn off the gate — `read_only` is
    // not a permission the caller may hold (§12 "Import grants no
    // additional permissions"; the value is nobody's to change), so
    // there is no `editSecret`-style escape hatch here.
    //
    // The mode difference is the §12 line's DELETION question and nothing
    // else:
    //  * MERGE (`forbidDeletion: false`): an omitted stored `read_only` key is
    //    NOT refused, because amendment 45's Layer-1 merge never drops a key —
    //    base-priority RETAINS the stored value (the candidate holds it
    //    identically, so the identity test passes and the import stores),
    //    and update-priority OVERWRITES it (the genuine change the
    //    identity test refuses). Merge therefore reaches the `read_only`
    //    boundary only through a real value change, which is the shipped
    //    §49 merge contract; forbidding omission would refuse a
    //    merge that changes nothing.
    //  * replaceDocument (`forbidDeletion: true`): omission IS a deletion of
    //    a protected value, so it is refused on the same FORBIDDEN boundary.
    //
    // Like the secret gate this is a `!dryRun` commit gate — a preview is not a
    // write and is not gated, matching the shipped secret-boundary rule.
    // The refusal is the FORBIDDEN class of `authorization.dart` ("the actor
    // may not change this node") — NOT `SECRET_ACCESS_DENIED`, which is
    // about WHO asks and is the secret family's code. The detail names the
    // OUTERMOST offending pointer and never the protected value (SEC-01), and
    // nothing is stored or delivered: the answer goes through the same
    // `_importRefused` pre-commit shape as every other Import refusal.
    if (!dryRun) {
      final readOnlyHit = _firstReadOnlyChange(
        local: storedTree,
        candidate: candidateTree,
        forbidDeletion: mode == ImportMode.replaceDocument,
        governingNode: (pointer) => _governingNode(registration.descriptor, pointer),
      );
      if (readOnlyHit != null) {
        return _importRefused(
          registration,
          AisetFailure(
            AisetErrorCode.forbidden,
            'The imported candidate changes a read-only path and §12 checks the '
                'read_only boundary on import',
            detail: 'Path \'$readOnlyHit\' is read-only',
          ),
          validation: validation,
        );
      }
    }
    // -- const boundary gate (closing F-A2-04) ----------------------
    // `SPEC.md` §12 checks the `const` boundary on import exactly as it
    // checks `read_only`. The const-VALUE direction is already covered: the
    // IO-04 re-validation below refuses a candidate whose value at a const
    // position differs from the declared value, in BOTH modes. What was
    // open is the DELETION direction, and only for `replaceDocument`: an
    // incoming file that simply omitted a stored const key deleted it
    // silently (finding F-A2-04). A merge never drops a key
    // (amendment 45), so the whole gate is mode-guarded to the
    // replacement and cannot fire on a merge. Commit-only like the
    // read_only and secret gates — a preview writes nothing. The refusal
    // is the FORBIDDEN class ("the descriptor forbids this", same as
    // read_only) and the detail names the OUTERMOST offending POINTER and
    // never the const value (SEC-01 value-free discipline).
    if (!dryRun && mode == ImportMode.replaceDocument) {
      final constHit = _firstConstDeletion(
        local: storedTree,
        candidate: candidateTree,
        governingNode: (pointer) => _governingNode(registration.descriptor, pointer),
      );
      if (constHit != null) {
        return _importRefused(
          registration,
          AisetFailure(
            AisetErrorCode.forbidden,
            'The imported candidate drops a const-declared path and §12 checks the '
                'const boundary on import',
            detail: 'Path \'$constHit\' is const-declared',
          ),
          validation: validation,
        );
      }
    }
    // -- redaction-marker key gate (closing R5-01) ----
    // `spec_aiset_extensions.md` D4 refuses the sentinel as a NAME a write
    // creates, and the operation path asks that in
    // `authorization.dart` (`_refuseCreatedMarkerKeys` for `set`, the rung of
    // `add` and `rename`). Import is the other door the SAME pasted blob
    // walks through: the candidate about to be stored is built from
    // the incoming text without ever running a staged
    // operation, so until R5-01 a document `{ box: { "REDACTED": 2 } }`
    // imported as a merge or a replacement stored the marker while
    // `set` of the identical blob refused it.
    //
    // The condition is the operation gate's, on the candidate instead of
    // on a submitted value: a key named the marker the STORED tree does
    // not already hold at the same position is a key this
    // import CREATES, and is refused. A marker name the stored document
    // already carries — a host's legacy row, seedable only through the
    // storage port because no write path creates one — keeps its
    // repair route: re-writing that value is not creating a
    // marker, exactly as a `set` on an existing key is
    // not.
    //
    // It runs on the FINAL candidate for BOTH modes and is
    // deliberately NOT mode-guarded like the const gate: a merge's candidate
    // carries an incoming marker key (Layer 1 stores the update side of an
    // absent position) and a replacement's carries every name of the incoming
    // file. The walk is CANDIDATE-driven, like
    // `_firstSecretWrite`: the question is what this import
    // brings in, so a marker name only the STORED tree holds is a
    // removal — the other half of the repair route — and is never
    // refused.
    //
    // Like the read_only and const gates this is a `!dryRun` commit
    // gate — a preview writes nothing, so it is not gated — and the
    // refusal is the FORBIDDEN class the two sibling import gates use,
    // NOT an `AisetVeto`: the import call has no operation to blame
    // and the shape an import refusal takes is the
    // code-level one (`_importRefused`). The detail names the OUTERMOST
    // offending pointer and never a value (SEC-01), and
    // nothing is stored or delivered.
    //
    // This is hostile-input REJECTION, not a redaction feature:
    // no read, view, export or import-preview path produces or consults
    // the marker, and this sweep runs only here, at the
    // commit-point candidate gates.
    if (!dryRun) {
      final markerHit = _firstNewMarkerKey(stored: storedTree, candidate: candidateTree);
      if (markerHit != null) {
        return _importRefused(
          registration,
          AisetFailure(
            AisetErrorCode.forbidden,
            'The imported candidate creates a \'$_redactionMarker\' key and D4 '
                'reserves that name for a redacted representation',
            detail: 'Path \'$markerHit\' creates the reserved name',
          ),
          validation: validation,
        );
      }
    }
    // IO-04: the CANDIDATE is what has to satisfy the descriptor — the merged
    // tree of a merge, the incoming source of a replacement. This
    // is the same check the commit runs immediately before the conditional
    // write.
    final mergeFailure = _revalidateText(registration, candidateText, registration.storage,
        relaxUndeclared: unknownNodes == ImportUnknownNodes.keep);
    if (mergeFailure != null) {
      return _importRefused(registration, mergeFailure, validation: validation);
    }
    final diff = _importDiffOf(current: storedTree, result: candidateTree);
    // The commit's change paths. A MERGE keeps the merged tree's
    // keys, exactly as slice 4a shipped it: the Layer-1 merge never
    // drops a key, so what the candidate holds is what the write
    // touches, and no existing batch expectation moves.
    // A REPLACEMENT also DELETES every stored key the incoming file
    // omits, and a deleted `restart`-policy key must not ride a
    // surviving `live` key's policy into a "no reload needed"
    // answer; naming the removed positions on both sides keeps
    // `_requiredPolicy`'s strictest-of rule honest for them.
    var changedPaths = mode == ImportMode.merge
        ? _importChangedPaths(candidateTree)
        : _importReplacementChangedPaths(
            stored: storedTree, candidate: candidateTree);
    if (droppedFromCandidate.isNotEmpty) {
      // A merged import whose DROP policy removed a stored top-level
      // key really does delete that position, so the removed key
      // contributes its apply policy to the strictest-of answer exactly
      // as a replacement's removed key does (the R2-04 rule, not a new
      // one). The list stays untouched when the policy removed nothing,
      // which is every shipped merge.
      changedPaths =
          {...changedPaths, for (final pointer in droppedFromCandidate) _topLevelPointerOf(pointer)}
              .toList()
            ..sort();
    }
    final reportedCandidate = _candidateForPrincipal(candidateText, registration, principal);
    if (reportedCandidate == null) {
      // The pipeline cannot report a candidate it has to withhold;
      // `_commit` refuses the same shape rather than echo unredacted bytes.
      return _importRefused(
        registration,
        AisetFailure(AisetErrorCode.validationError, 'The imported candidate is not projectable'),
        validation: validation,
      );
    }
    final candidateRevision = sourceRevisionOfText(candidateText);
    // The token this call answers with. A confirmation replays the
    // reviewed BASE ([review.base]) so the conditional write below
    // expects the revision the USER saw; a preview, and a one-shot
    // confirmation that presents no token (a caller that reviews and
    // commits in the same call, with no review window to bind),
    // binds to the base this call read ([reviewedPair]) — exactly the
    // pre-token behaviour, so an existing headless merge caller is unchanged.
    final issuedReview = AisetImportReview(
      // A PREVIEW always reports the base THIS call read — that is
      // the whole identity of the review it is issuing, and it
      // must not inherit the base of a token merely replayed to re-preview.
      // A COMMIT drives its conditional write from the
      // reviewed base it was given, falling back to the
      // state it read for a no-token one-shot.
      base: dryRun ? reviewedPair : (review?.base ?? reviewedPair),
      incomingSourceRevision: incomingRevision,
      candidateDigest: candidateRevision,
      mode: mode,
      preference: mode == ImportMode.merge ? preference : null,
      arrayMode: mode == ImportMode.merge ? arrayMode : null,
      loadPreference: mode == ImportMode.merge ? loadPreference : null,
      preserveLocalSecrets: mode == ImportMode.merge ? preserveLocalSecrets : null,
      policyDigest: policyDigest,
    );
    if (dryRun) {
      // Steps a-d and the diff, and no more: no probe, no recheck, no commit,
      // no apply, no audit, no notification. The REVIEW is the answer's whole
      // point: it is the identity the confirmation has to replay.
      return AisetImportResult(
        document: documentId,
        validation: validation,
        candidateText: reportedCandidate,
        diff: diff,
        stored: false,
        review: issuedReview,
        // A preview reports what the policy WOULD do, so a host UI can show
        // it; the preview still writes nothing.
        droppedUndeclared: droppedUndeclared,
        keptUndeclared: keptUndeclared,
        filledFromHost: filledFromHost,
        filledFromDefault: filledFromDefault,
      );
    }

    // -- probe (closing R-P1-02) ------------------------------------
    // `applyOperations` runs the host pre-commit probe between its
    // validate/preserve stages and the commit gate, so §12's
    // replacement commit runs the SAME `_runProbes` here, after the
    // IO-04 candidate re-validation and the diff/change-path computation and
    // BEFORE the [_commit] gate entry — the exact rung
    // `applyOperations` puts it on. `proposal_1.md` item 1 asks the
    // replacement to use "the same permission, PROBE and CAS
    // checks"; the CAS and permission checks already matched and now the
    // probe does too.
    //
    // A veto is a refusal VALUE: the import answers
    // `_importRefused` with the probe's own failure, does NOT
    // call `_commit`, stores nothing and notifies nobody — the host's
    // veto stands. (A probe failure — throw, veto or timeout — is
    // reported as the single `rejected` audit record of the
    // `_importRefused` shape every other pre-commit refusal uses; the
    // probe path runs through [CallbackRunner.call], not `guarded`, so
    // no `callback_failed` record is emitted for it.)
    //
    // MERGE deliberately keeps shipping behavior and runs NO probe:
    // DECISION(import-probe-parity). The ~53 headless merge callers
    // (the shipped slice-4a import surface) never had a probe
    // run against them; starting one for merge would change what an
    // EXISTING caller stores (a candidate that saved before would now be
    // vetoed), which is a behavior change for merge and outside
    // `proposal_1.md` item 1. This is a BACKWARD-COMPAT preservation for
    // the shipped merge mode ONLY — NOT a claim that a merge candidate
    // should evade the host's veto on the merits. If the coordinator/user
    // decide the probe belongs on merge too, that is a §12-level
    // product decision (flagged, not made here). The NEW `replaceDocument`
    // mode has zero existing callers, so running the probe on it closes
    // R-P1-02 with no backward-compat cost.
    if (mode == ImportMode.replaceDocument) {
      final probeFailure = await _runProbes(state, candidateText, changedPaths);
      if (probeFailure != null) {
        return _importRefused(registration, probeFailure, validation: validation);
      }
    }

    // -- commit through the one write path, under the one gate -----------------
    // Same shape as `applyOperations`: everything up to here runs OUTSIDE the
    // gate, the recheck and the conditional write run inside it, and the
    // notification the commit PREPARES is delivered after the gate is released
    // (finding R2-05).
    //
    // The expected pair is the one the REVIEW saw. That is the entire
    // point of the token: deriving it from [state] again would make the
    // conditional write protect only the bytes this call read, so
    // an edit that landed between the preview and the confirmation would
    // be overwritten and the import would still answer `stored: true`
    // (`proposal_1.md` item 1).
    final outcome = await _awaitWrite(() => _commit(
          registration: registration,
          state: state,
          expected: issuedReview.base,
          candidateText: candidateText,
          // The candidate is a fresh whole-document write, so
          // every top-level entry is a change path; an
          // undeclared key among them contributes `restart` exactly as
          // an equivalent batch would.
          changedPaths: changedPaths,
          issues: validation.issues,
          principal: principal,
          captured: (layers: layers, resolver: resolver, registry: registry),
          // The keep policy's relaxation is a property of
          // THIS reviewed import, so the recheck inside the gate has to agree
          // with the candidate check above. No other caller passes it.
          relaxUndeclared: unknownNodes == ImportUnknownNodes.keep,
        ));
    final delivery = outcome.delivery;
    if (delivery != null) await _deliver(delivery);
    final write = outcome.result;
    return AisetImportResult(
      document: documentId,
      validation: validation,
      candidateText: write.candidateText,
      diff: diff,
      stored: write.stored,
      write: write,
      // The token the write actually presented.
      review: issuedReview,
      failure: write.failure,
      droppedUndeclared: droppedUndeclared,
      keptUndeclared: keptUndeclared,
      filledFromHost: filledFromHost,
      filledFromDefault: filledFromDefault,
    );
  }

  /// An Import refusal before the commit: nothing was merged,
  /// nothing is stored, and nothing is delivered.
  AisetImportResult _importRefused(
    AisetDocumentRegistration registration,
    AisetFailure failure, {
    AisetValidationResult? validation,
    AisetImportReview? review,
  }) {
    _audit('rejected', {
      'document': registration.documentId,
      'code': failure.code,
      if (failure.detail != null) 'detail': failure.detail,
    });
    return AisetImportResult(
      document: registration.documentId,
      validation: validation,
      stored: false,
      diff: AisetImportDiff.empty,
      review: review,
      failure: failure,
    );
  }

  /// Why the presented [presented] review token does not describe
  /// THIS confirmation, or `null` when it does.
  ///
  /// This is the part of the binding that is about the CALLER rather than the
  /// store: the confirmation must replay the same incoming
  /// document and the same mode and option set the preview
  /// answered with, so a review is never
  /// confirmed under a different file or a different set of merge
  /// options than the one it reviewed. A moved BASE is not
  /// decided here at all — that is `REVISION_CONFLICT`, the existing
  /// pipeline answer of [_checkPair] inside the commit.
  ///
  /// A pre-token review reports no mode/options ([AisetImportReview.mode]
  /// and friends are null), so a confirmation through
  /// the pre-token path has nothing to compare and is
  /// bound only by its base pair. The same holds for the policy digest of a
  /// review made without the optional import policies: a
  /// `null` digest is the DEFAULT policy, so a pre-feature token agrees
  /// with a default-mode confirmation and refuses against a
  /// confirmation that passed a policy (`SPEC_.md` "the chosen
  /// policy value participates in the review binding").
  AisetFailure? _importReviewMismatch({
    required AisetImportReview presented,
    required ImportMode mode,
    required MergePreference preference,
    required ArrayMergeMode arrayMode,
    required LoadPreference loadPreference,
    required bool preserveLocalSecrets,
    required String incomingRevision,
    String? policyDigest,
  }) {
    if (!presented.base.isComplete) {
      return AisetFailure(
        AisetErrorCode.revisionRequired,
        'The presented review carries no complete base revision pair');
    }
    if (presented.incomingSourceRevision != incomingRevision) {
      return AisetFailure(
        AisetErrorCode.badRequest,
        'The reviewed document is not the document presented for commit',
        detail: 'reviewed=${presented.incomingSourceRevision} presented=$incomingRevision',
      );
    }
    if (presented.policyDigest != policyDigest) {
      return AisetFailure(
        AisetErrorCode.badRequest,
        'The review was made under a different import policy than this confirmation',
      );
    }
    if (presented.mode == null) {
      // A pre-token review bound base + input only; the
      // base pair is checked by the commit itself.
      return null;
    }
    if (presented.mode != mode) {
      return AisetFailure(
        AisetErrorCode.badRequest,
        'The review was made for a ${presented.mode!.label} import and this is a '
            '${mode.label} import',
      );
    }
    if (mode == ImportMode.merge) {
      if (presented.preference != preference ||
          presented.arrayMode != arrayMode ||
          presented.loadPreference != loadPreference ||
          presented.preserveLocalSecrets != preserveLocalSecrets) {
        return AisetFailure(
          AisetErrorCode.badRequest,
          'The review was made with a different merge option set than this confirmation',
        );
      }
    }
    return null;
  }

  /// Exports an external copy of the CURRENT stored source of
  /// [documentId] (`SPEC.md` amendment 12, `SPEC_.md` amendment 45; SEC-03,
  /// IO-07, IO-02).
  ///
  /// The call is a read-only transform: it never commits, never takes the
  /// write gate, and changes neither the revision, nor the active settings, nor
  /// the authoritative source. The candidate a caller may hold
  /// ("exporting a candidate does not commit it") is out of this
  /// primitive's reach: it exports the SAVED source, which is
  /// exactly what amendment 45's omission guarantee is stated over.
  ///
  /// By default ([exportSecrets] false, the safe path) every node whose
  /// descriptor resolves `secret: true` — the same inheritance
  /// rule the SEC-01 surfaces answer with, [_governingNode] — and its
  /// whole subtree are OMITTED from the copy. The omission is a CST DELETION:
  /// each outermost secret is spliced out with `applyRemove`, so the comments
  /// and formatting of the non-secret parts survive (amendment 12: comments
  /// and formatting are emitted where the security policy allows). The key is
  /// absent, never replaced by a placeholder, star string or null — that is
  /// precisely what lets a later merged import leave the local
  /// secret alone (under base-or-update merge an absent key is not a
  /// write; pinned by the IO-07 test). [AisetExportResult.secretStripped]
  /// labels the copy a secret-stripped copy. A stripped copy can be
  /// incomplete for the descriptor — a `required` secret is now
  /// absent — and the copy is deliberately NOT fixed up: validation remains
  /// the authority on that, which is why the flag exists for the UI to
  /// surface.
  ///
  /// With `exportSecrets: true` the stored text is returned verbatim. That is
  /// the only branch that exposes secret bytes, so it requires BOTH
  /// [AisetPermission.exportSecret] and [AisetPermission.readSecret]; a
  /// refusal is the honest answer for either missing ([failure] set,
  /// [AisetExportResult.sourceText] null). A request is NEVER silently
  /// downgraded to the omission form: amendment 45 defines the
  /// include path as a distinct permissioned operation. The normal
  /// source-read permission [AisetPermission.readSource] is required by
  /// every form; an unknown [documentId] is answered as a
  /// `NOT_FOUND`-class value, so the exception the read surfaces throw
  /// never crosses this boundary.
  ///
  /// When the document's ROOT itself is a secret and
  /// [exportSecrets] is false, the whole document is the secret and
  /// omission has nothing to strip down to: the call refuses with
  /// `SECRET_ACCESS_DENIED` rather than answer with a copy of the secret
  /// or an empty document. A stored source this engine cannot
  /// re-parse, or a splice it cannot perform, is refused with the
  /// source's own code and exports nothing; nothing is ever
  /// partially exported.
  ///
  /// Acknowledged limitation, recorded here because amendment 45 requires it
  /// to stay visible: merge replaces arrays wholesale, so a
  /// secret inside an array is still overwritten by a later merged
  /// import of even a perfectly stripped copy. Element-wise array
  /// merge is `SPEC_.md` amendment 49 (slice 4c); this primitive neither
  /// waits for it nor hides it.
  Future<AisetExportResult> exportDocument(
    String documentId, {
    required Principal principal,
    bool exportSecrets = false,
  }) async {
    // -- authorize: the caller-error checks run before the
    // store is touched, as on every other surface; an unknown document is
    // the `NOT_FOUND` value, exactly as Import answers it.
    final AisetDocumentRegistration registration;
    try {
      registration = registrationOf(documentId);
    } on AisetFailure catch (error) {
      // An unregistered id is a caller error the read surfaces throw; the
      // Export answer is the failure value instead.
      return _exportRefused(documentId, error);
    }
    if (!principal.has(AisetPermission.readSource)) {
      return _exportRefused(
          documentId,
          AisetFailure(AisetErrorCode.forbidden,
              'Principal lacks the ${AisetPermission.readSource} permission'));
    }
    if (exportSecrets) {
      for (final permission in [AisetPermission.exportSecret, AisetPermission.readSecret]) {
        if (!principal.has(permission)) {
          return _exportRefused(
              documentId,
              AisetFailure(AisetErrorCode.forbidden,
                  'Exporting secrets requires the $permission permission'));
        }
      }
    }

    final state = _states[documentId] ?? await _reload(documentId);
    // The cached state is the FULL internal snapshot (the SEC-01
    // projection is applied only to the copies `_authorized` hands
    // out), so these bytes are the authoritative source. Handing them
    // out is what the gates above authorized: the verbatim form
    // requires the secret read permission, the omission form never
    // leaves a secret in the copy.
    final source = state.sourceText;

    // -- the verbatim form: full bytes, both secret permissions held.
    if (exportSecrets) {
      return AisetExportResult(document: documentId, sourceText: source, secretStripped: false);
    }

    // -- the omission form: cut every outermost secret subtree with one
    // source-preserving splice per cut.
    final outcome = _exportOmittedSource(
      source: source,
      origin: documentId,
      governingNode: (pointer) => _governingNode(registration.descriptor, pointer),
    );
    final failure = outcome.failure;
    if (failure != null) return _exportRefused(documentId, failure);
    return AisetExportResult(
      document: documentId,
      sourceText: outcome.text,
      secretStripped: outcome.secretStripped,
    );
  }

  /// The explicit, read-only view of the adapter's last known good
  /// (`SPEC.md` amendment 14's mandatory `loadLkg` operation; the
  /// outcome model of amendment 11; closes the `settings_load_lkg`
  /// half of T-64).
  ///
  /// This is the user-facing "show what the backup chain holds right now"
  /// command, deliberately SEPARATE from the bootstrap's automatic
  /// fallback: `bootstrap/run.dart` consults the same host-wired
  /// [AisetLastKnownGoodLoader] seam by itself and never calls this
  /// method ("load and `loadLkg` are separate calls", amendment 11).
  ///
  /// The order and the five answers:
  ///
  /// 1. an unregistered id is the `NOT_FOUND` [registrationOf] throws,
  ///    checked BEFORE the permission — the caller-error precedence every
  ///    read surface uses (as [exportDocument] does);
  /// 2. a principal without [AisetPermission.loadLkg] is the
  ///    `FORBIDDEN` [_require] throws. The permission was declared
  ///    unenforced until this surface landed (T-64), and neither the
  ///    capability nor the seam is consulted for a refused call;
  /// 2a. an OPAQUE document is the `UNSUPPORTED_CAPABILITY`
  ///    [_refuseOpaque] throws, checked immediately after the
  ///    registration and before the capability and the seam. This is the
  ///    surface [_reload] does not cover, and it must
  ///    refuse for the same reason every other parse-implying
  ///    surface does (`spec_aiset_extensions.md` A-P6: the
  ///    bytes of an opaque document are never parsed): the
  ///    candidate below is built by [buildSnapshot], i.e.
  ///    the full JSON5 parse and descriptor validation path.
  ///    An earlier note here called `loadLkg` "already inert" for an
  ///    opaque document; that was true ONLY of the
  ///    memory store, which declares [AisetStorageCapabilities.loadLkg]
  ///    false and so answers `unavailable` before
  ///    reaching anything. An io adapter configured with a backup
  ///    chain reports `loadLkg` true, so a host wiring an
  ///    opaque io+last-known-good vault would otherwise get a
  ///    PARSED snapshot handed through this surface.
  ///    The gate is therefore explicit, and
  ///    consistent with [_reload] rather than delegated to a capability
  ///    flag a different adapter may set differently.
  /// 3. [AisetLoadLkgOutcome.unavailable] — the adapter declares no
  ///    `load_lkg` capability, or the host wired no seam. A missing
  ///    capability is reported missing and NEVER imitated by an empty
  ///    success (amendment 11), so the seam is not called;
  /// 4. [AisetLoadLkgOutcome.absent] — the adapter and seam are in place and
  ///    the chain has no slots at all. The seam's `NOT_FOUND` is the honest
  ///    signal, because it is the port's established confirmed-absence
  ///    answer; the adapter's `NO_VALID_BACKUP` is NOT mapped here even
  ///    though an io adapter raises it for an empty chain too,
  ///    because the same code is what that walk reports when slots exist
  ///    and none of them is valid, and calling that "absent" would
  ///    erase the distinction amendment 11 asks for;
  /// 5. [AisetLoadLkgOutcome.recovered] with the candidate validated
  ///    against THIS document's descriptor by the pipeline's own
  ///    [buildSnapshot] (`loadedFrom: 'lkg'`, the same single validator the
  ///    bootstrap uses so no second rule set exists);
  ///    [AisetLoadLkgOutcome.allBackupsInvalid] when the seam answers
  ///    `NO_VALID_BACKUP` or a candidate fails validation — parse error or
  ///    descriptor rejection — the bootstrap's own rule;
  /// 6. [AisetLoadLkgOutcome.storageError] when the fallback could not be
  ///    consulted: any other [AisetFailure] the seam throws, or a failure
  ///    outside its contract. Such a failure is never classified as a
  ///    recovery, and a forbidden / not-found / IO answer never
  ///    becomes a snapshot.
  ///
  /// **Read-only.** Nothing is committed and the service's cached
  /// state is not adopted: the recovered copy is REPORTED, and LKG-01's
  /// "a fallback MUST NOT overwrite an invalid current source" holds because
  /// this method has no write path at all. Promoting a recovered copy to the
  /// authoritative source is the separate destructive `rollback` command.
  ///
  /// The recovered snapshot is the caller [principal]'s authorization
  /// projection through the one [_authorized] filter every snapshot surface
  /// uses, so the fallback bytes cannot hand a declared secret to a
  /// principal that [load] redacts it from (finding R2-03's rule,
  /// SEC-01 "on every surface").
  Future<AisetLoadLkgResult> loadLkg(
    String documentId, {
    required Principal principal,
  }) async {
    final registration = registrationOf(documentId);
    _require(principal, AisetPermission.loadLkg);
    // The gate [_reload] would have run for every other
    // read surface: `loadLkg` builds its candidate with
    // [buildSnapshot] — the full parse and descriptor-validation path —
    // so an opaque document must be refused HERE. The refusal
    // sits after the permission check and before the
    // capability check, exactly like the two other explicit
    // gates of this service (`descriptorSourceOf` and
    // `subscribe`), so the answer never depends on which
    // capability flag the adapter happens to declare:
    // memory says `loadLkg: false` and would have answered
    // `unavailable`, an io adapter with a backup chain says true and
    // would have PARSED the vault (A-P6).
    if (registration.opaque) _refuseOpaque(registration);

    if (!registration.storage.capabilities.loadLkg) {
      return const AisetLoadLkgResult.unavailable(
        detail: 'the adapter declared no `load_lkg` capability',
      );
    }
    final seam = registration.lastKnownGood;
    if (seam == null) {
      return const AisetLoadLkgResult.unavailable(
        detail: 'the host wired no LKG loader for this document',
      );
    }

    final AisetStoredDocument lkg;
    try {
      lkg = await seam();
    } on AisetFailure catch (failure) {
      if (failure.code == AisetErrorCode.notFound) {
        return AisetLoadLkgResult.absent(detail: failure.message);
      }
      if (failure.code == AisetErrorCode.noValidBackup) {
        return AisetLoadLkgResult.allBackupsInvalid(failure: failure);
      }
      // Any other stable code is the adapter's own storage answer: a
      // fallback that could not be consulted, never a recovery.
      return AisetLoadLkgResult.storageError(failure: failure);
    } on Object catch (error) {
      // The seam failed outside its contract. With no reachable backup the
      // result is a storage error and never permission to treat the
      // document as recovered (SPEC.md amendment 11).
      return AisetLoadLkgResult.storageError(
        failure: AisetFailure(
          AisetErrorCode.storageError,
          'The last-known-good load failed outside its contract '
              '(${error.runtimeType}); the fallback was not consulted and '
              'the current source stands (SPEC.md amendment 11)',
        ),
      );
    }

    final AisetSnapshot candidate;
    try {
      candidate = await buildSnapshot(
        registration: registration,
        sourceText: lkg.sourceText,
        sourceRevision: lkg.revision,
        activeTree: null,
        activeRevision: lkg.revision,
        loadedFrom: 'lkg',
        limits: limits,
        registryRevision: registryRevisionOf(registration));
    } on Object catch (error) {
      // The fallback bytes do not even parse: no valid backup, and the
      // current source stands untouched.
      return AisetLoadLkgResult.allBackupsInvalid(
        failure: AisetFailure(
          AisetErrorCode.noValidBackup,
          'The last-known-good candidate is not valid source '
              '(${error is Json5SourceException ? error.message : error.runtimeType}); '
              'NO_VALID_BACKUP, never a half-recovered view '
              '(SPEC.md amendment 11)',
        ),
      );
    }
    if (candidate.invalidOnDisk) {
      return AisetLoadLkgResult.allBackupsInvalid(
        failure: AisetFailure(
          AisetErrorCode.noValidBackup,
          'The last-known-good candidate is itself invalid for this '
              'descriptor (${_lkgFirstIssue(candidate)}); the result is '
              'NO_VALID_BACKUP, never a half-recovered view '
              '(SPEC.md amendment 11)',
        ));
    }
    // The candidate validated; report it and change nothing. The cached
    // `_states` entry is NOT adopted (LKG-01).
    return AisetLoadLkgResult.recovered(
      snapshot: _authorized(candidate, principal),
      lkgRevision: lkg.revision,
    );
  }

  /// An Export refusal: nothing was read out, nothing is stored, and the
  /// audit names the code and the document — never a value.
  AisetExportResult _exportRefused(String documentId, AisetFailure failure) {
    _audit('rejected', {
      'document': documentId,
      'code': failure.code,
      if (failure.detail != null) 'detail': failure.detail,
    });
    return AisetExportResult(
      document: documentId,
      secretStripped: false,
      failure: failure,
    );
  }

  /// Diagnoses [documentId] and, only when [fix] asks for a repair, applies
  /// the requested repair classes (`SPEC.md` amendment 9's doctor, the
  /// mandatory surface of amendment 14; acceptance DOC-01; the §4e design B).
  ///
  /// **Report-only unless [fix] requests a repair, and every write is
  /// delegated to [applyOperations]:** this method contains no
  /// commit call and no write gate of its own, so the pipeline
  /// keeps its two `_commit` call sites (design B3,
  /// DECISION(notify-gate)). A read-only diagnosis
  /// ([AisetDoctorFixRequest.none], the default) touches nothing at all: the
  /// stored source stays byte-for-byte identical.
  ///
  /// The order, and what each step answers:
  ///
  /// 1. [fix] is resolved FIRST. A class name the doctor does not
  ///    know throws `BAD_REQUEST` with the baseline's
  ///    `Unknown fix class(es): …` message before the document is resolved or
  ///    read, so an invalid request is a CALLER error and never a
  ///    [AisetDoctorReport.skipped] entry (design B1).
  /// 2. an unregistered id is the `NOT_FOUND` [registrationOf] throws, then
  ///    [AisetPermission.readEffective] is the `FORBIDDEN` [_require]
  ///    throws — the baseline's gate (`doctor.py:165`).
  /// 3. [expected], when given, is the precondition every revision-bound call
  ///    has: [_checkPair] answers `REVISION_REQUIRED` / `REVISION_CONFLICT`, and
  ///    nothing is read or written first. The repair itself always
  ///    presents the pair this call just read, as the baseline's
  ///    `expected_revision=revision` does.
  /// 4. the report. The issues are the ones the pipeline's own
  ///    snapshot analysis produced — resolution issues and the
  ///    constraint walk over the resolved tree — annotated with the
  ///    repair class that could handle each (see `doctor.dart`). A
  ///    source that does not parse is reported the way every
  ///    other surface reports it: ONE `parse` issue at the root
  ///    pointer, `valid: false`, nothing planned.
  /// 5. the repair, when a class was requested and something is
  ///    repairable. The gates are the pipeline's, in this order:
  ///    * no `settings_write` → every requested repair is SKIPPED with
  ///      `forbidden: <message>`, using [applyOperations]' own
  ///      wording for the same missing permission, and nothing is attempted;
  ///    * DOC-01's all-repaired-or-nothing gate —
  ///      [_doctorStillInvalidReason] builds the candidate with the same
  ///      [buildCandidate] the write runs and refuses the BATCH when the
  ///      requested repairs would leave any blocking issue: every
  ///      requested path is then skipped with
  ///      `the document would still be invalid: <path> [<rule>]` and nothing is
  ///      attempted. This composes with, and does not replace, the atomicity of
  ///      step 6 (design B5);
  ///    * the secret posture is NOT re-implemented here: it is
  ///      `applyOperations`' per-operation authorization, so a repair that would
  ///      touch a secret-governed position is refused by the write with the
  ///      existing `Path '<pointer>' is a secret subtree` message and surfaces as
  ///      a skip, exactly as the s4c-fix import precedent does (design B4).
  ///      Unreadable-secret PATHS never get that far: the classifier gives them
  ///      no class and therefore no `before`/`after`, which is why no report of
  ///      this method can contain a secret value.
  /// 6. the write, if all of that passed: the planned operations,
  ///    ordered so the batch is applicable (every `set` in plan order, then
  ///    every `drop` innermost-first and array-index-descending), handed to
  ///    [applyOperations] as ONE batch under ONE conditional write
  ///    (`SPEC.md` amendment 8). Whatever that call reports is what happened: a
  ///    refusal is not retried, and its message becomes the skip
  ///    reason of every requested repair. On a stored write the
  ///    issues the batch repaired are marked
  ///    [AisetDoctorIssue.resolved], and [AisetDoctorReport.valid]
  ///    reports the document valid.
  ///
  /// Returns the report; it never answers a refusal as a
  /// failed repair. A caller-error throw (steps 1 to 3) is the only
  /// exception, and `NOT_FOUND`/`FORBIDDEN` keep the throwing shape the other
  /// read surfaces have.
  Future<AisetDoctorReport> doctor(
    String documentId, {
    required Principal principal,
    AisetDoctorFixRequest fix = const AisetDoctorFixRequest.none(),
    RevisionPair? expected,
  }) async {
    // -- the caller's argument, before anything is read -------------------
    final classes = fix.resolved;
    final registration = registrationOf(documentId);
    _require(principal, AisetPermission.readEffective);

    final AisetSnapshot state;
    try {
      state = _states[documentId] ?? await _reload(documentId);
    } on Json5SourceException catch (error) {
      // A source this engine cannot parse has no snapshot and no structure to
      // repair. The report is the parser's own answer at the root pointer,
      // exactly the shape every other surface gives a corrupt source
      // (`rule: 'parse'` at `''`); the revision token comes straight from the
      // adapter because no state could be built. NOTHING is written, so the
      // `expected` precondition has nothing to protect here: a stale pair on
      // an unparseable source is reported as the parse failure the
      // operator asked about rather than as a conflict.
      final revision = (await registration.storage.read()).revision;
      return AisetDoctorReport(
        document: documentId,
        revision: revision,
        descriptorRevision: registration.descriptor.revision,
        valid: false,
        issues: [
          AisetDoctorIssue(
            path: '',
            rule: 'parse',
            message: error.message,
            severity: AisetSeverity.error,
            fix: null,
          ),
        ],
        fixes: const [],
        skipped: const [],
        applied: false,
        newRevision: null,
      );
    }
    if (expected != null) {
      final failure = _checkPair(state, expected);
      if (failure != null) throw failure;
    }

    final issues = _doctorAnnotate(
      issues: state.issues,
      registration: registration,
      stored: state.storedTree,
      document: state.document,
    );
    final planned = _doctorPlans(issues);
    final report = AisetDoctorReport(
      document: documentId,
      revision: state.sourceRevision,
      descriptorRevision: state.descriptorRevision,
      valid: !state.invalidOnDisk,
      issues: issues,
      fixes: const [],
      skipped: [
        for (final plan in planned)
          if (!classes.contains(plan.fixClass))
            AisetDoctorSkip(
              path: plan.operation.path,
              reason: 'class not requested: ${plan.fixClass.label}',
            ),
      ],
      applied: false,
      newRevision: null,
    );
    final requested = [
      for (final plan in planned)
        if (classes.contains(plan.fixClass)) plan
    ];
    if (requested.isEmpty) return report;

    // -- the write gates, in the baseline's order -----------------------------
    // The write permission is asked of the ONE gate every other surface
    // uses [_require], and its own words become the skip reason; the
    // refusal is audited the way every other refusal of this service is.
    AisetFailure? denied;
    try {
      _require(principal, AisetPermission.write);
    } on AisetFailure catch (failure) {
      denied = failure;
    }
    if (denied != null) {
      return _doctorNotApplied(report,
          skipped: [
            for (final plan in requested)
              AisetDoctorSkip(
                  path: plan.operation.path, reason: 'forbidden: ${denied.message}')
          ]);
    }
    final operations = _doctorOrderedOperations(requested);
    final stillInvalid = _doctorStillInvalidReason(
      sourceText: state.sourceText,
      operations: operations,
      registration: registration,
      principal: principal,
      limits: limits,
    );
    if (stillInvalid != null) {
      return _doctorNotApplied(report,
          skipped: [
            for (final plan in requested)
              AisetDoctorSkip(path: plan.operation.path, reason: stillInvalid)
          ]);
    }

    // -- the one delegated write ------------------------------------------
    final written = await applyOperations(
      documentId,
      operations,
      expected: RevisionPair(
        source: state.sourceRevision,
        descriptor: state.descriptorRevision,
      ),
      principal: principal,
    );
    final failure = written.failure;
    if (!written.stored) {
      // The delegated write audited its own refusal; the doctor adds
      // nothing to that record and reports the reason.
      return _doctorNotApplied(
        report,
        skipped: [
          for (final plan in requested)
            AisetDoctorSkip(
                path: plan.operation.path,
                reason: failure?.message ?? 'the write did not store the candidate')
        ]);
    }
    final repaired = {for (final operation in operations) operation.path};
    return AisetDoctorReport(
      document: documentId,
      revision: report.revision,
      descriptorRevision: report.descriptorRevision,
      valid: true,
      issues: [
        for (final issue in report.issues)
          if (repaired.contains(issue.repairTarget)) _doctorResolved(issue) else issue
      ],
      fixes: [for (final plan in requested) plan.toFix()],
      skipped: report.skipped,
      applied: true,
      newRevision: written.revision,
    );
  }

  /// The report of a diagnosis whose requested repairs were not applied. The
  /// document is untouched, so [AisetDoctorReport.valid] keeps the validity
  /// the diagnosis found.
  ///
  /// This adds NO audit event of its own. A write refusal is audited
  /// `rejected` by [applyOperations] (or by [_refused] before it), an invalid
  /// source by [_adoptRead]'s `invalid_document`, and a diagnosis that
  /// intended nothing is not a pipeline event — the doctor
  /// invents no second audit surface.
  AisetDoctorReport _doctorNotApplied(AisetDoctorReport report,
      {required List<AisetDoctorSkip> skipped}) {
    return AisetDoctorReport(
      document: report.document,
      revision: report.revision,
      descriptorRevision: report.descriptorRevision,
      valid: report.valid,
      issues: report.issues,
      fixes: const [],
      skipped: [...report.skipped, ...skipped],
      applied: false,
      newRevision: null,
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
    bool relaxUndeclared = false,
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
    final revalidated = _revalidateText(registration, candidateText, storage,
        relaxUndeclared: relaxUndeclared);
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
  /// [relaxUndeclared] is the whole-document Import's
  /// [ImportUnknownNodes.keep] policy: the two undeclared-key rules leave the
  /// failure set and nothing else does. Every other caller passes nothing, so
  /// the shipped strict check is what runs.
  AisetFailure? _revalidateText(
      AisetDocumentRegistration registration, String candidateText, AisetStorage storage,
      {bool relaxUndeclared = false}) {
    final Json5Document candidate;
    try {
      candidate = Json5Document(candidateText, origin: registration.documentId);
    } on Json5SourceException catch (error) {
      return AisetFailure(AisetErrorCode.parseError, error.message,
          issues: [AisetIssue(rule: 'parse', path: '', message: error.message)]);
    }
    final issues = AisetIssueList();
    issues.addAll(_resolveAndValidate(candidate.storedValue(), registration, limits));
    if (relaxUndeclared) {
      // The same relaxation, applied to the same two rules.
      final strict = issues.errors.where((issue) => !_isUndeclaredIssue(issue)).toList();
      if (strict.isEmpty) return null;
      return AisetFailure(AisetErrorCode.validationError, 'Candidate configuration is invalid',
          issues: strict);
    }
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

  /// Emits one audit record to the host sink.
  ///
  /// Every audit event of this service is emitted through here — the
  /// `operations` record a write emits after a successful CAS, the
  /// `rejected` record of every refusal, and every `callback_failed`
  /// record a [CallbackRunner] reports — so [deliverAuditRecord]
  /// is the ONE containment rule that covers them all. The optional
  /// `onAuditSinkFailure` diagnostic of `proposal_1.md` item 3
  /// rides along here, so no event of this service can fail
  /// into silence.
  void _audit(String name, Map<String, Object?> payload) =>
      deliverAuditRecord(_auditSink, name, payload, onSinkFailure: _auditSinkFailure);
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


/// The Import secret-write gate: the outermost pointer at which the merged
/// candidate [merged] WRITES a secret relative to the pre-import stored tree
/// [local], or `null` when it writes none.
///
/// A secret is written when the candidate does not hold the local secret
/// content identically at a secret-governed position: a value overwrite, a
/// fresh secret the local document does not have, or a changed secret
/// subtree (`SPEC.md` amendment 12: an import respects the same secret
/// boundaries as a staged write; `SPEC_.md` 49 §49.4's permission model).
/// Amendment 45's other direction needs no case for an object: the Layer-1
/// merge never drops a key, so a secret the incoming copy merely OMITS
/// survives unchanged and is not a write — which is why the check runs after
/// the Layer-2 pass and not before it.
///
/// Secrecy is answered ONLY by [governingNode] — the service's
/// [_governingNode], the one resolution every other SEC-01 surface uses — and
/// the nested question by the Layer-2 walk [_localHoldsSecret], so the gate
/// cannot call a node secret that another surface calls open. Values are
/// compared only where a decision is taken, never as a whole-tree deep diff.
/// The answer is a pointer: no value leaves this function.
String? _firstSecretWrite({
  required Object? local,
  required Object? merged,
  required _SecretGovernance governingNode,
}) {
  String? walk(Object? localValue, bool localHas, Object? mergedValue, String pointer) {
    if (governingNode(pointer)?.secret ?? false) {
      // The outermost secret at or below this pointer, so its WHOLE
      // subtree is the unit: an identical value is no write, and anything
      // else — overwrite, fresh insertion, reshaped subtree — is one.
      if (!localHas) return pointer;
      return sameTreeValue(localValue, mergedValue) ? null : pointer;
    }
    if (isObjectValue(mergedValue)) {
      final mergedMap = (mergedValue! as Map<Object?, Object?>).cast<Object?, Object?>();
      final Map<Object?, Object?>? localMap =
          localHas && isObjectValue(localValue) ? localValue! as Map<Object?, Object?> : null;
      for (final entry in mergedMap.entries) {
        final key = entry.key! as String;
        final has = localMap != null && mapHas(localMap, key);
        final hit = walk(
          has ? localMap[key] : null,
          has,
          entry.value,
          '$pointer/${escapeToken(key)}',
        );
        if (hit != null) return hit;
      }
      return null;
    }
    if (isArrayValue(mergedValue)) {
      final mergedList = mergedValue! as List<Object?>;
      final List<Object?>? localList =
          localHas && isArrayValue(localValue) ? localValue! as List<Object?> : null;
      if (localList == null) {
        // No local array here, so every element is the import's own: a
        // secret among them is a fresh secret write, found by descending.
        for (var index = 0; index < mergedList.length; index++) {
          final hit = walk(null, false, mergedList[index], '$pointer/$index');
          if (hit != null) return hit;
        }
        return null;
      }
      // An open array whose element positions the merge may reorder or
      // replace: element INDEXES carry no stable meaning, so the secret
      // content of the two arrays is settled as a multiset instead. A
      // local secret element the candidate no longer holds identically
      // was overwritten or dropped by the array replacement (the
      // amendment-45 hole MRG-06 exists for), and a candidate secret
      // element the local document does not hold is a fresh insertion;
      // either is a write. Order alone is not one.
      for (final (list, other) in [(localList, mergedList), (mergedList, localList)]) {
        for (var index = 0; index < list.length; index++) {
          final element = list[index];
          final at = '$pointer/$index';
          if (!_localHoldsSecret(at, element, governingNode)) continue;
          if (other.any((candidate) => sameTreeValue(candidate, element))) continue;
          return _outermostSecretWithin(at, element, governingNode) ?? at;
        }
      }
      return null;
    }
    // A scalar candidate (or a shape collision) under an open ancestor whose
    // local value held secret content below it: the collision replaced that
    // subtree, which is a change to it.
    if (localHas && _localHoldsSecret(pointer, localValue, governingNode)) {
      return _outermostSecretWithin(pointer, localValue, governingNode);
    }
    return null;
  }

  return walk(local, true, merged, '');
}

/// The replacement-mode half of the Import secret gate: the outermost
/// pointer at which a whole-document REPLACEMENT candidate
/// [candidate] DESTROYS a secret the local document [local]
/// holds, or `null` when it destroys none.
///
/// [_firstSecretWrite] answers the write question by descending the
/// CANDIDATE tree, and that is complete for a merge: amendment 45's
/// Layer-1 merge never drops a key, so a local secret the candidate omits
/// cannot exist in a merged result. A whole-document replacement is the
/// opposite shape — it replaces the entire tree, and a secret-governed
/// position the incoming file omits is genuinely DELETED, which
/// amendment 45's excuse does not cover. §12 checks the `secret`
/// boundaries on import, so for a replacement the walk also runs in the
/// LOCAL direction: every local position whose governing node is secret,
/// or under which secret content sits, must still be held identically by the
/// candidate. An absent position, an array that no longer holds the element, a
/// shape collision and an overwrite are all one answer: the local
/// secret is destroyed.
///
/// Secrecy is answered ONLY by [governingNode] — the service's
/// [_governingNode], the one resolution every other SEC-01 surface uses —
/// and the nested question by [_localHoldsSecret], exactly as
/// [_firstSecretWrite] does. Values are compared only where a decision is
/// taken; the answer is a pointer and no value leaves this function.
String? _firstSecretDeletion({
  required Object? local,
  required Object? candidate,
  required _SecretGovernance governingNode,
}) {
  String? walk(Object? localValue, Object? candidateValue, bool candidateHas, String pointer) {
    if (governingNode(pointer)?.secret ?? false) {
      // The outermost local secret: its WHOLE subtree must survive
      // identically at the same position, or it has been destroyed.
      if (!candidateHas) return pointer;
      return sameTreeValue(localValue, candidateValue) ? null : pointer;
    }
    if (isObjectValue(localValue)) {
      final localMap = localValue! as Map<Object?, Object?>;
      final Map<Object?, Object?>? candidateMap =
          candidateHas && isObjectValue(candidateValue) ? candidateValue! as Map<Object?, Object?> : null;
      for (final entry in localMap.entries) {
        final key = entry.key! as String;
        final has = candidateMap != null && mapHas(candidateMap, key);
        final hit = walk(
          entry.value,
          has ? candidateMap[key] : null,
          has,
          '$pointer/${escapeToken(key)}',
        );
        if (hit != null) return hit;
      }
      return null;
    }
    if (isArrayValue(localValue)) {
      // Each secret local array ELEMENT by content must still be held
      // identically by the candidate array, in any position — the same
      // multiset rule [_firstSecretWrite] applies to a merged array,
      // mirrored to the local direction so a replacement that drops a secret
      // element is caught exactly as a merge that reorders one is.
      final localList = localValue! as List<Object?>;
      final List<Object?>? candidateList = candidateHas && isArrayValue(candidateValue)
          ? candidateValue! as List<Object?>
          : null;
      for (var index = 0; index < localList.length; index++) {
        final element = localList[index];
        final at = '$pointer/$index';
        if (!_localHoldsSecret(at, element, governingNode)) continue;
        if (candidateList == null || !candidateList.any((kept) => sameTreeValue(kept, element))) {
          return _outermostSecretWithin(at, element, governingNode) ?? at;
        }
      }
      return null;
    }
    // A local scalar under an open ancestor that is not itself declared
    // secret holds nothing secret below it (the declared case returned
    // above), so there is nothing to protect at or below this position.
    return null;
  }

  return walk(local, candidate, true, '');
}

/// The Import `read_only` gate: the outermost pointer at which the
/// candidate [candidate] violates a `read_only` boundary the
/// stored tree [local] holds, or `null` when it violates none.
///
/// `SPEC.md` §12 ("Checked on import: … `read_only`, `const`, `secret`
/// boundaries") makes the `read_only` protection a WRITE rule
/// that an import cannot slip past, exactly as a staged write is stopped by
/// `authorization.dart`'s `_authorizeWrite` (which refuses a change to a
/// stored `read_only` node with `FORBIDDEN`). Finding R-P1-01: the import path had
/// no analogue of that gate, so both modes could silently
/// overwrite a `read_only` value, and the new `replaceDocument` mode could additionally
/// DELETE one.
///
/// The walk runs in the LOCAL direction like [_firstSecretDeletion]: every
/// stored position whose governing node resolves `readOnly` (the compiler INHERITS
/// `read_only` into every descendant, so a leaf under a `read_only` object ancestor is
/// itself `read_only` and is caught at the ancestor) must be held by the
/// candidate IDENTICALLY at the same position, or it was changed.
/// Governance is answered ONLY by [governingNode] — the service's [_governingNode], the one
/// resolution every other §12 boundary surface asks — so a node cannot be
/// `read_only` to one surface and open to another. Values are compared only where a
/// decision is taken; the answer is a POINTER and no value leaves this function
/// (SEC-01 value-free discipline).
///
/// [forbidDeletion] separates the two modes, matching §12: when it is true
/// (`replaceDocument`) a candidate that OMITS a stored `read_only` position is a deletion of a
/// protected value and is refused; when it is false (`merge`) omission is NOT a
/// refusal because amendment 45's Layer-1 merge never drops a key — a stored `read_only`
/// key the incoming file omits is RETAINED identically, so the merge reaches the
/// `read_only` boundary only through a genuine value change, which the identity test
/// already refuses.
String? _firstReadOnlyChange({
  required Object? local,
  required Object? candidate,
  required bool forbidDeletion,
  required _SecretGovernance governingNode,
}) {
  String? walk(Object? localValue, Object? candidateValue, bool candidateHas, String pointer) {
    if (governingNode(pointer)?.readOnly ?? false) {
      // The outermost `read_only` position at or below this pointer: its WHOLE
      // subtree is the protected unit. An omitted position is a deletion
      // (refused only for a replacement), and a value the candidate does
      // not hold identically is an overwrite (refused for both modes).
      if (!candidateHas) return forbidDeletion ? pointer : null;
      return sameTreeValue(localValue, candidateValue) ? null : pointer;
    }
    if (isObjectValue(localValue)) {
      final localMap = localValue! as Map<Object?, Object?>;
      final Map<Object?, Object?>? candidateMap = candidateHas && isObjectValue(candidateValue)
          ? candidateValue! as Map<Object?, Object?>
          : null;
      for (final entry in localMap.entries) {
        final key = entry.key! as String;
        final has = candidateMap != null && mapHas(candidateMap, key);
        final hit = walk(
          entry.value,
          has ? candidateMap[key] : null,
          has,
          '$pointer/${escapeToken(key)}',
        );
        if (hit != null) return hit;
      }
      return null;
    }
    if (isArrayValue(localValue)) {
      // A `read_only` array ELEMENT is protected at its POSITION, not as
      // a content multiset: unlike the secret gate (which compares secret array
      // content by identity because the merge may reorder an array), `read_only`
      // says "this value at this index is not yours to change", so a candidate array is
      // descended by index and each `read_only` element compared positionally. A
      // candidate array shorter than the local one is the deletion case; the
      // replace-vs-merge rule for [forbidDeletion] applies exactly as in the object
      // branch.
      final localList = localValue! as List<Object?>;
      final List<Object?>? candidateList =
          candidateHas && isArrayValue(candidateValue) ? candidateValue! as List<Object?> : null;
      for (var index = 0; index < localList.length; index++) {
        final has = candidateList != null && index < candidateList.length;
        final hit = walk(
          localList[index],
          has ? candidateList[index] : null,
          has,
          '$pointer/$index',
        );
        if (hit != null) return hit;
      }
      return null;
    }
    // A local scalar under an open ancestor that is not itself declared
    // `read_only` holds nothing protected below it (the declared case
    // returned above), so there is nothing to guard at or below this position.
    return null;
  }

  return walk(local, candidate, true, '');
}

/// The Import `const` DELETION gate (finding F-A2-04): the outermost pointer
/// the stored tree [local] holds and the candidate [candidate] OMITS
/// entirely whose governing node declares `const`, or `null` when the
/// candidate drops no const-declared position.
///
/// `SPEC.md` §12 ("Checked on import: … `read_only`, `const`, `secret`
/// boundaries") checks the const boundary on import exactly as it checks
/// the read_only one. The const-VALUE direction needs no gate here: the
/// IO-04 re-validation the import already runs refuses any candidate whose
/// value at a const position differs from the declared value, in BOTH
/// modes. What was open was the DELETION direction of `replaceDocument`:
/// an incoming file that simply omits a stored const key used to delete it
/// silently. A merge never drops a key (amendment 45), so the caller
/// guards this whole gate to [ImportMode.replaceDocument] and no
/// `forbidDeletion` flag is needed here.
///
/// The walk runs in the LOCAL direction like [_firstSecretDeletion] and
/// [_firstReadOnlyChange], and governance is answered ONLY by
/// [governingNode] — the service's [_governingNode], the one resolution
/// every other §12 boundary surface asks. Unlike `read_only`, `const`
/// is NOT inherited, so each position asks its own declaration.
/// A const position the candidate HOLDS is not descended: the value
/// equality the const validator enforces fixes the WHOLE subtree of a
/// declared const to the declared value, so anything below a held const
/// position is already decided elsewhere. The answer is a POINTER and no
/// value leaves this function (SEC-01 value-free discipline).
String? _firstConstDeletion({
  required Object? local,
  required Object? candidate,
  required _SecretGovernance governingNode,
}) {
  String? walk(Object? localValue, Object? candidateValue, bool candidateHas, String pointer) {
    if (governingNode(pointer)?.hasConst ?? false) {
      // The outermost const-declared position: only a MISSING key is this
      // gate's answer; a present value — equal or not — belongs to the
      // const validator, so there is nothing to descend below a
      // held position.
      return candidateHas ? null : pointer;
    }
    if (isObjectValue(localValue)) {
      final localMap = localValue! as Map<Object?, Object?>;
      final Map<Object?, Object?>? candidateMap = candidateHas && isObjectValue(candidateValue)
          ? candidateValue! as Map<Object?, Object?>
          : null;
      for (final entry in localMap.entries) {
        final key = entry.key! as String;
        final has = candidateMap != null && mapHas(candidateMap, key);
        final hit = walk(
          entry.value,
          has ? candidateMap[key] : null,
          has,
          '$pointer/${escapeToken(key)}',
        );
        if (hit != null) return hit;
      }
      return null;
    }
    if (isArrayValue(localValue)) {
      // POSITION, not a multiset: a stored const element at an index the
      // candidate array no longer reaches is a deletion, the same
      // index-wise descent the `read_only` gate applies.
      final localList = localValue! as List<Object?>;
      final List<Object?>? candidateList =
          candidateHas && isArrayValue(candidateValue) ? candidateValue! as List<Object?> : null;
      for (var index = 0; index < localList.length; index++) {
        final has = candidateList != null && index < candidateList.length;
        final hit = walk(
          localList[index],
          has ? candidateList[index] : null,
          has,
          '$pointer/$index',
        );
        if (hit != null) return hit;
      }
      return null;
    }
    // A local scalar under an open ancestor that is not itself declared
    // const holds nothing fixed below it (the declared case
    // returned above), so there is nothing to guard at this position.
    return null;
  }

  return walk(local, candidate, true, '');
}

/// The A-P6 opaque refusal: one message and one code for
/// every surface that must not parse or validate an opaque body.
///
/// Lives here, at the top level of the same part library, because
/// the refusal belongs to the INVARIANT and not to one class:
/// `AisetService`'s instance gate forwards here, and the engine's own
/// head-guards in `candidate.dart` (`buildCandidate`,
/// `_resolveAndValidate`, `validateResolved`) call this directly, so the
/// answer a host gets cannot drift with the door it came
/// through. Loud by construction: `UNSUPPORTED_CAPABILITY`, never a
/// partial check presented as validation.
Never _refuseOpaqueRegistration(AisetDocumentRegistration registration) {
  throw AisetFailure(
    AisetErrorCode.unsupportedCapability,
    'Document \'${registration.documentId}\' is opaque: its bytes are never '
        'parsed or validated',
    detail: 'an opaque document (spec_aiset_extensions.md A-P6) is read and '
        'replaced whole through readOpaque and writeOpaque; its descriptor '
        'is the placeholder of kOpaquePlaceholderDescriptor and validates nothing',
  );
}

/// The Import redaction-marker gate (closing finding R5-01): the outermost
/// pointer whose NAME the candidate [candidate] creates as
/// `_redactionMarker` and the stored tree [stored] does not already hold at
/// the same position, or `null` when the candidate creates no reserved name.
///
/// `spec_aiset_extensions.md` D4 refuses the sentinel as the name of a key a
/// write CREATES. `authorization.dart` asks that of every staged operation;
/// this is the same question of the ONE remaining write route that builds a
/// candidate without running one — Import, whose merged or replaced tree comes
/// straight from the incoming text. The condition is deliberately the
/// operation gate's: a marker name the stored document already carries is only
/// being re-written (the repair route for a host's legacy row, reachable
/// only through the storage port because no write path creates one), while a
/// name the stored tree does not hold at that position is a creation and is
/// reported.
///
/// The walk is CANDIDATE-driven, like [_firstSecretWrite]: the answer is about
/// the tree about to be stored, so a name that appears only in the stored
/// document and vanishes from the candidate is a removal, which D4
/// never refuses (renaming or dropping the row is the other half of the same
/// repair). Descent keeps the pointer position honest: an object child the
/// stored tree lacks, and an array element past the stored array's end,
/// both count as "not held", so a marker nested inside a
/// container this import brings in is a creation one level down. The answer is
/// a POINTER and no value leaves this function (SEC-01
/// value-free discipline); the marker comparison is the exact,
/// case-sensitive spelling, as it is in `authorization.dart`.
String? _firstNewMarkerKey({required Object? stored, required Object? candidate}) {
  String? walk(Object? candidateValue, Object? storedValue, bool storedHas, String pointer) {
    if (isObjectValue(candidateValue)) {
      final candidateMap = candidateValue! as Map<Object?, Object?>;
      final Map<Object?, Object?>? storedMap =
          storedHas && isObjectValue(storedValue) ? storedValue! as Map<Object?, Object?> : null;
      // Whether THIS container already carries the reserved name. An absent
      // stored container counts as not holding it, because this candidate
      // is what brings the name in — the same reading
      // `_refuseCreatedMarkerKeys` gives a submitted value whose parent does
      // not exist yet.
      final parentHolds = storedMap != null && mapHas(storedMap, _redactionMarker);
      for (final entry in candidateMap.entries) {
        final key = entry.key! as String;
        if (key == _redactionMarker && !parentHolds) {
          return '$pointer/$_redactionMarker';
        }
        final childHolds = storedMap != null && mapHas(storedMap, key);
        final hit = walk(
          entry.value,
          childHolds ? storedMap[key] : null,
          childHolds,
          '$pointer/${escapeToken(key)}',
        );
        if (hit != null) return hit;
      }
      return null;
    }
    if (isArrayValue(candidateValue)) {
      // Position, as in the `read_only` and `const` gates: an element
      // the stored array does not reach is a creation, and a marker key
      // inside an object the stored document holds at the same
      // index is answered by descending into it.
      final candidateList = candidateValue! as List<Object?>;
      final List<Object?>? storedList =
          storedHas && isArrayValue(storedValue) ? storedValue! as List<Object?> : null;
      for (var index = 0; index < candidateList.length; index++) {
        final has = storedList != null && index < storedList.length;
        final hit = walk(
          candidateList[index],
          has ? storedList[index] : null,
          has,
          '$pointer/$index',
        );
        if (hit != null) return hit;
      }
      return null;
    }
    // A scalar candidate holds no key, so there is
    // nothing reserved to find below this position.
    return null;
  }

  return walk(candidate, stored, true, '');
}

/// The outermost pointer at or below [pointer] whose governing node is
/// declared secret within the value [value], or `null` when it holds no
/// secret value.
///
/// Only used to NAME the position an open array element or a shape collision
/// changed; the caller has already decided a secret is written there.
String? _outermostSecretWithin(String pointer, Object? value, _SecretGovernance governingNode) {
  if (isMissing(value)) return null;
  if (governingNode(pointer)?.secret ?? false) return pointer;
  if (isObjectValue(value)) {
    final map = (value! as Map<Object?, Object?>).cast<Object?, Object?>();
    for (final entry in map.entries) {
      final hit = _outermostSecretWithin(
        '$pointer/${escapeToken(entry.key! as String)}',
        entry.value,
        governingNode,
      );
      if (hit != null) return hit;
    }
    return null;
  }
  if (isArrayValue(value)) {
    final items = value! as List<Object?>;
    for (var index = 0; index < items.length; index++) {
      final hit = _outermostSecretWithin('$pointer/$index', items[index], governingNode);
      if (hit != null) return hit;
    }
  }
  return null;
}
