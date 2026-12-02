part of 'bootstrap.dart';

/// Executes one [AisetBootstrap.run] in the exact amendment-11
/// order. The whole of step 1 is a pure computation over the
/// parameters: no [AisetStorage] method has been called when a
/// parameter rejection returns, and no later step re-opens the
/// source decision.
Future<AisetBootstrapResult> runAisetBootstrap(AisetBootstrap bootstrap) async {
  final mode = bootstrap.source.mode;
  final storage = bootstrap.source.storage;
  final documentId = bootstrap.documentId;
  final caps = storage.capabilities;
  final service = bootstrap.service ??
      AisetService(
        limits: bootstrap.limits,
        audit: bootstrap.audit,
        onAuditSinkFailure: bootstrap.onAuditSinkFailure,
      );

  /// Builds and audits one result. The revision comes from
  /// the snapshot the run ends on, with the empty revision of
  /// the never-stored placeholder reported as `null` (there is
  /// nothing stored to CAS against).
  AisetBootstrapResult emit(
    AisetBootstrapOutcome outcome, {
    AisetStorageOutcome? read,
    AisetFailure? failure,
    List<String> notes = const [],
    AisetSnapshot? snapshot,
    AisetBootstrapSession? session,
  }) {
    final summary =
        AisetBootstrapResult.summaryOf(outcome, read, mode, documentId);
    final effective = snapshot ?? session?.snapshot;
    final rev = effective?.sourceRevision;
    final result = AisetBootstrapResult(
      outcome: outcome,
      readOutcome: read,
      mode: mode,
      documentId: documentId,
      capabilities: caps,
      summary: failure == null ? summary : '$summary [${failure.code}]',
      revision: (rev == null || rev.isEmpty) ? null : rev,
      descriptorRevision: effective?.descriptorRevision,
      session: session,
      snapshot: effective,
      failure: failure,
      notes: notes,
    );
    // The host sink goes through the audit boundary, so a sink that
    // throws on the bootstrap's own record cannot
    // lose the result the run has already built. The optional
    // `onAuditSinkFailure` diagnostic rides along, so the lost
    // record is at least reported to the host value-free.
    deliverAuditRecord(bootstrap.audit, 'bootstrap', {
      'document': documentId,
      'outcome': outcome.label,
      'mode': mode.label,
      if (read != null) 'read': read.label,
      if (failure != null) 'code': failure.code,
      if (notes.isNotEmpty) 'notes': List<String>.unmodifiable(notes),
    }, onSinkFailure: bootstrap.onAuditSinkFailure);
    return result;
  }

  // -- 1. Decide the source from PARAMETERS only (STO-06). --------------
  // Typed mode, matching adapter, non-empty id, parsable
  // seed, compiling descriptor, principal able to read.
  // A rejection here is [AisetBootstrapOutcome.invalidParameters]
  // (or the principal's forbidden failure) with the run having
  // performed NO storage call: the mode is never discovered by
  // reading the document, and the seed policy is data that
  // could not peek at content even if it wanted to
  // (`SPEC.md` amendment 11; acceptance STO-06).
  if (documentId.isEmpty) {
    return emit(
      AisetBootstrapOutcome.invalidParameters,
      failure:
          AisetFailure(AisetErrorCode.badRequest, 'The bootstrap document id is empty'),
    );
  }
  final adapterMode = caps.mode;
  if (adapterMode != mode) {
    return emit(
      AisetBootstrapOutcome.invalidParameters,
      failure: AisetFailure(
        AisetErrorCode.badRequest,
        'The chosen source mode "${mode.label}" does not match the delivered '
            'adapter, which declares mode "${adapterMode.label}"; the '
            'bootstrap never substitutes one backend for another '
            '(SPEC.md amendment 10: no hidden substitution)',
      ),
    );
  }
  final source = bootstrap.source;
  var profileUnverified = false;
  if (source is AisetBootstrapSourceRemoteApi) {
    // The declared profile vs the adapter's
    // self-description (the `aiset_remote` adapters name
    // their profile at the start of the capabilities note).
    // A note naming ONLY the other profile is a
    // parameter-level mismatch; a note naming neither is
    // accepted with the [AisetBootstrapNote.remoteProfileUnverified]
    // note, because a host may wrap a profile adapter in its
    // own object. The check reads a parameter object,
    // never the document.
    final note = caps.note;
    final namesService = note.contains(AisetRemoteProfile.aisetService.label);
    final namesDocumentApi = note.contains(AisetRemoteProfile.documentApi.label);
    if (namesService &&
        !namesDocumentApi &&
        source.profile != AisetRemoteProfile.aisetService) {
      return emit(
        AisetBootstrapOutcome.invalidParameters,
        failure: AisetFailure(
          AisetErrorCode.badRequest,
          'The declared remote profile "${source.profile.label}" contradicts '
              'the delivered adapter, whose capabilities note describes '
              '"${AisetRemoteProfile.aisetService.label}"; the profile is '
              'decided from the parameters and never re-guessed from a read',
        ),
      );
    }
    if (namesDocumentApi &&
        !namesService &&
        source.profile != AisetRemoteProfile.documentApi) {
      return emit(
        AisetBootstrapOutcome.invalidParameters,
        failure: AisetFailure(
          AisetErrorCode.badRequest,
          'The declared remote profile "${source.profile.label}" contradicts '
              'the delivered adapter, whose capabilities note describes '
              '"${AisetRemoteProfile.documentApi.label}"; the profile is '
              'decided from the parameters and never re-guessed from a read',
        ),
      );
    }
    profileUnverified = !namesService && !namesDocumentApi;
  }
  final seedText = bootstrap.seedText;
  if (seedText != null) {
    try {
      Json5Document(seedText, origin: documentId);
    } on Json5SourceException catch (error) {
      return emit(
        AisetBootstrapOutcome.invalidParameters,
        failure: AisetFailure(
          AisetErrorCode.badRequest,
          'The seed text is not valid JSON5/template source (${error.message}); '
              'a corrupt seed would create the invalid-on-source state this '
              'run exists to avoid',
        ),
      );
    }
  }
  try {
    compileDescriptor(
      bootstrap.descriptorSource,
      typedefSources: bootstrap.typedefSources,
      fragments: bootstrap.fragments,
    );
  } on DescriptorException catch (error) {
    return emit(
      AisetBootstrapOutcome.invalidParameters,
      failure: AisetFailure(
        AisetErrorCode.invalidDescriptor,
        'The bootstrap descriptor does not compile (${error.message})',
      ),
    );
  } on Json5SourceException catch (error) {
    // A descriptor (or typedef/fragment source) that is not even
    // parseable JSON5: `compileDescriptor` raises the PARSER's
    // exception there, not a `DescriptorException`, and `run()`
    // promises never to throw for a parameter
    // rejection — "a descriptor that does not compile" is exactly
    // this class (`AisetBootstrapOutcome.invalidParameters`). The
    // seed check above catches the same union for the
    // same reason.
    return emit(
      AisetBootstrapOutcome.invalidParameters,
      failure: AisetFailure(
        AisetErrorCode.invalidDescriptor,
        'The bootstrap descriptor does not compile (${error.message})',
      ),
    );
  }
  if (!bootstrap.principal.has(AisetPermission.readEffective)) {
    // A parameter-level truth checked WITHOUT asking the
    // source: the pipeline refuses this principal on the first
    // read, and a refusal is a FORBIDDEN outcome —
    // never an absent document. Surfacing it here is the
    // same classification with zero storage calls, and it keeps
    // the guarantee that a forbidden run writes nothing.
    return emit(
      AisetBootstrapOutcome.failed,
      read: AisetStorageOutcome.forbidden,
      failure: AisetFailure(
        AisetErrorCode.forbidden,
        'Principal \'${bootstrap.principal.id}\' lacks '
            '${AisetPermission.readEffective}; the initial load cannot run '
            'and nothing will be written',
      ),
    );
  }

  // -- 2. Probe read, through the NORMAL pipeline path. -----------
  // The registration performs no I/O; [AisetService.load] is the
  // pipeline's own read + [buildSnapshot], so the bootstrap
  // duplicates zero pipeline logic and the probe's validity
  // verdict IS the load's validation.
  service.register(AisetDocumentRegistration(
    documentId: documentId,
    storage: storage,
    descriptorSource: bootstrap.descriptorSource,
    resolver: bootstrap.resolver,
    typedefSources: bootstrap.typedefSources,
    fragments: bootstrap.fragments,
    layers: bootstrap.layers,
    allowSingleWriterStorage: bootstrap.allowSingleWriterStorage,
    // The host's seam MIRRORS onto the registration so the
    // explicit `AisetService.loadLkg` view works for a
    // bootstrapped session. The run's own automatic fallback
    // below reads `bootstrap.lastKnownGood` directly and is
    // unaffected (amendment 11: "load and `loadLkg` are
    // separate calls").
    lastKnownGood: bootstrap.lastKnownGood,
  ));
  final registration = service.registrationOf(documentId);
  final probe = await _loadClass(service, bootstrap);
  final baseNotes = [if (profileUnverified) AisetBootstrapNote.remoteProfileUnverified];

  // -- 3.–6. Act on the read class. Each branch names the
  // amendment rule it executes; NONE of them writes
  // outside a confirmed absence, and NONE treats a failure
  // as absence (STO-05).
  switch (probe.outcome) {
    case AisetStorageOutcome.presentValid:
      // -- 6. The valid document is registered and loaded;
      // the session IS the pipeline's state (amendment 11's
      // initial load ends by handing results to the host).
      return emit(
        AisetBootstrapOutcome.loaded,
        read: AisetStorageOutcome.presentValid,
        session: AisetBootstrapSession(
          service: service,
          registration: registration,
          snapshot: probe.snapshot!,
          principal: bootstrap.principal,
        ),
        notes: baseNotes,
      );

    case AisetStorageOutcome.presentInvalid:
    // -- 4. Invalid-on-disk follows the backup/LKG policy
    // (amendment 11, LKG-01): the descriptor rejected a
    // document that parsed; the bytes on the source stand
    // untouched.
    case AisetStorageOutcome.invalid:
      // The source itself reported a corrupt document (the
      // invalid marker of an adapter or the host bridge). Same
      // policy; the distinct read class stays visible in the
      // result.
      return _recoverOrReport(bootstrap, service, registration, emit, probe, baseNotes);

    case AisetStorageOutcome.absent:
      // -- 3. The ONLY class a seed may act on, and even
      // here the write goes through the port's
      // `createIfAbsent`, so two racing first launches converge
      // on one document instead of overwriting each other
      // (amendment 11).
      if (seedText == null || !bootstrap.seedPolicy.allowInitialCreate) {
        // Confirmed absence, nothing to create: the
        // session starts EMPTY and NOTHING is written to the
        // authoritative source. The snapshot is a clearly
        // labeled in-memory placeholder with an EMPTY
        // revision — no token exists to CAS against, and the
        // pipeline's revision gate answers `REVISION_REQUIRED`
        // until the document really exists
        // ([AisetBootstrapSession.reread] is the way to adopt an
        // external create).
        return emit(
          AisetBootstrapOutcome.startedEmpty,
          read: AisetStorageOutcome.absent,
          session: AisetBootstrapSession(
            service: service,
            registration: registration,
            snapshot: await _emptySnapshot(service, registration, bootstrap.principal),
            principal: bootstrap.principal,
          ),
          notes: [
            ...baseNotes,
            AisetBootstrapNote.emptyNotStored,
            if (seedText != null) AisetBootstrapNote.seedPolicyDenied,
          ],
        );
      }
      return _seedAndReport(bootstrap, service, registration, emit, baseNotes);

    case AisetStorageOutcome.forbidden:
    case AisetStorageOutcome.unavailable:
      // -- 5. Surfaced AS THEMSELVES: the read failure is
      // the outcome, the source state is not modified and NO
      // seed is written — "a read error never authorizes
      // overwriting a document with defaults" (amendment 11);
      // the `aiset_service` profile's absent-or-unreadable
      // `STORAGE_ERROR` trap lands exactly here: load
      // failed means DO NOTHING and require the host's
      // decision, never "absent" (STO-05, the A45 finding).
      return emit(
        AisetBootstrapOutcome.failed,
        read: probe.outcome,
        failure: probe.failure,
        notes: baseNotes,
      );
  }
}

/// The seed attempt of amendment 11's step 3, in the port's
/// vocabulary. No branch writes twice and no branch treats a
/// refusal, an uncertainty or an unconfirmed state as a license
/// for a blind write (the A45 lesson, applied to every source).
Future<AisetBootstrapResult> _seedAndReport(
  AisetBootstrap bootstrap,
  AisetService service,
  AisetDocumentRegistration registration,
  AisetBootstrapResult Function(AisetBootstrapOutcome outcome,
      {AisetStorageOutcome? read,
      AisetFailure? failure,
      List<String> notes,
      AisetSnapshot? snapshot,
      AisetBootstrapSession? session}) emit,
  List<String> baseNotes,
) async {
  final seedText = bootstrap.seedText!;
  AisetBootstrapResult seeded(_Probe after, List<String> notes) {
    if (after.outcome == AisetStorageOutcome.presentValid) {
      return emit(
        AisetBootstrapOutcome.seeded,
        read: AisetStorageOutcome.absent,
        session: AisetBootstrapSession(
          service: service,
          registration: registration,
          snapshot: after.snapshot!,
          principal: bootstrap.principal,
        ),
        notes: notes,
      );
    }
    // The create landed or converged, but the
    // document the re-read found is NOT a usable
    // state: the create is never repeated and nothing
    // further is written (amendment 8).
    return emit(
      AisetBootstrapOutcome.failed,
      read: after.outcome,
      failure: after.failure ??
          AisetFailure(
            AisetErrorCode.storageError,
            'The initial create did not lead to a valid loaded document '
                '(${after.outcome.label}); nothing further is written '
                '(SPEC.md amendment 8)',
          ),
      notes: [...notes, AisetBootstrapNote.createUncertainRechecked],
    );
  }

  final AisetCommitResult create;
  try {
    create = await bootstrap.source.storage.createIfAbsent(seedText);
  } on Object catch (error) {
    final failure = error is AisetFailure
        ? error
        : AisetFailure(
            AisetErrorCode.storageError,
            'The initial create threw (${error.runtimeType}) after it was '
                'called; the landing cannot be excluded — the state is '
                're-read, never the create repeated (SPEC.md amendment 8)',
          );
    if (failure.code == AisetErrorCode.unsupportedCapability) {
      // THE A45 STORY, told honestly: the `aiset_service`
      // profile throws exactly this when its pre-check cannot
      // tell absence from an unreadable file, and a host
      // without an atomic create refuses the same way. The
      // seed is NOT written, no blind CAS substitutes for
      // it, and the host is told where first-run creation must
      // happen instead: out of band, or through a source whose
      // create is expressible (`document_api`).
      return emit(
        AisetBootstrapOutcome.firstRunBlocked,
        read: AisetStorageOutcome.absent,
        failure: failure,
        notes: baseNotes,
      );
    }
    return emit(
      AisetBootstrapOutcome.failed,
      read: AisetStorageOutcome.absent,
      failure: failure,
      notes: baseNotes,
    );
  }
  switch (create.status) {
    case AisetCommitStatus.committed:
      // The create landed; the session reads the REAL
      // stored bytes back through the pipeline, so the revision
      // bootstrap and editors share is the store's own token,
      // never a locally computed guess.
      return seeded(await _loadClass(service, bootstrap), baseNotes);
    case AisetCommitStatus.alreadyExists:
      // A racing launch won the create; its bytes are
      // adopted (the port's convergence answer — never a failure
      // of this run, and no overwrite either way).
      return seeded(
        await _loadClass(service, bootstrap),
        [...baseNotes, AisetBootstrapNote.createConverged],
      );
    case AisetCommitStatus.uncertain:
      // The create may have landed: the state is RE-READ
      // and ONLY the observed truth changes the answer — a
      // second create is the blind repeat amendment 8 forbids.
      final after = await _loadClass(service, bootstrap);
      if (after.outcome == AisetStorageOutcome.presentValid) {
        return seeded(
          after,
          [...baseNotes, AisetBootstrapNote.createUncertainRechecked],
        );
      }
      return emit(
        AisetBootstrapOutcome.failed,
        read: AisetStorageOutcome.absent,
        failure: AisetFailure(
          AisetErrorCode.storageError,
          'The outcome of the initial create could not be established and '
              'the re-read found no usable document; the create will not be '
              'repeated (SPEC.md amendment 8)',
          detail: create.detail,
        ),
        notes: [...baseNotes, AisetBootstrapNote.createUncertainRechecked],
      );
    case AisetCommitStatus.rejected:
    case AisetCommitStatus.revisionConflict:
      if (create.detail.contains(AisetErrorCode.unsupportedCapability)) {
        // A refusal phrased in the port's RESULT rather than a
        // throw — the established in-tree shape (the
        // `UNSUPPORTED_CAPABILITY: ` detail prefix the
        // single-writer gate and the host bridge use). Same
        // honest first-run story.
        return emit(
          AisetBootstrapOutcome.firstRunBlocked,
          read: AisetStorageOutcome.absent,
          failure: AisetFailure(
            AisetErrorCode.unsupportedCapability,
            'This source cannot create a first document; the seed was not '
                'written and the source state was not modified — create the '
                'document out of band or use a source whose create-if-absent '
                'is atomic (SPEC.md amendments 10 and 11)',
            detail: create.detail,
          ),
          notes: baseNotes,
        );
      }
      // A refusal is a refusal: NO blind CAS follows
      // (amendment 11 and the A45 lesson — an unconfirmed
      // state never licenses a write).
      return emit(
        AisetBootstrapOutcome.failed,
        read: AisetStorageOutcome.absent,
        failure: AisetFailure(
          AisetErrorCode.storageError,
          'The initial create was refused; nothing was written and the seed '
              'is not applied by any other path',
          detail: create.detail,
        ),
        notes: baseNotes,
      );
  }
}

/// Amendment 11's LKG policy for an invalid current source,
/// and its honest reporting (LKG-01).
Future<AisetBootstrapResult> _recoverOrReport(
  AisetBootstrap bootstrap,
  AisetService service,
  AisetDocumentRegistration registration,
  AisetBootstrapResult Function(AisetBootstrapOutcome outcome,
      {AisetStorageOutcome? read,
      AisetFailure? failure,
      List<String> notes,
      AisetSnapshot? snapshot,
      AisetBootstrapSession? session}) emit,
  _Probe probe,
  List<String> baseNotes,
) async {
  final caps = bootstrap.source.storage.capabilities;
  final seam = bootstrap.lastKnownGood;
  if (seam == null || !caps.loadLkg) {
    // A backend that declares no `loadLkg` has no fallback to
    // consult, and a remote or host backend without a backup
    // gets NO LKG promise from a local non-authoritative cache
    // (`SPEC.md` amendment 11). The invalid source is
    // surfaced — not overwritten, not re-seeded.
    return emit(
      AisetBootstrapOutcome.failed,
      read: probe.outcome,
      failure: probe.failure,
      notes: [...baseNotes, AisetBootstrapNote.lkgNotConsulted],
    );
  }
  final AisetStoredDocument lkg;
  try {
    // `load` and `loadLkg` are SEPARATE calls (amendment
    // 11): the seam is the storage owner's own fallback command,
    // never the port read that just failed.
    lkg = await seam();
  } on Object catch (error) {
    final failure = error is AisetFailure
        ? error
        : AisetFailure(
            AisetErrorCode.noValidBackup,
            'The last-known-good load failed outside its contract '
                '(${error.runtimeType}); with no reachable backup the '
                'result is NO_VALID_BACKUP, never permission to overwrite '
                'the invalid source',
          );
    return emit(
      AisetBootstrapOutcome.failed,
      read: probe.outcome,
      failure: failure.code == AisetErrorCode.noValidBackup
          ? failure
          : AisetFailure(
              AisetErrorCode.noValidBackup,
              'The last-known-good load failed (${failure.code}); with no '
                  'valid backup the result is NO_VALID_BACKUP '
                  '(SPEC.md amendment 11)',
              detail: failure.message,
            ),
      notes: [...baseNotes, AisetBootstrapNote.lkgCandidateInvalid],
    );
  }
  // The candidate must validate against THIS descriptor before
  // the run may call it a recovery — the pipeline's own
  // [buildSnapshot] is the validator, so no second rule set
  // exists and no extra port read happens.
  final AisetSnapshot candidate;
  try {
    candidate = await buildSnapshot(
      registration: registration,
      sourceText: lkg.sourceText,
      sourceRevision: lkg.revision,
      activeTree: null,
      activeRevision: lkg.revision,
      loadedFrom: 'lkg',
      limits: service.limits,
      registryRevision: service.registryRevisionOf(registration),
    );
  } on Object catch (error) {
    // The fallback bytes do not even parse: no valid
    // backup, and the invalid current source stands.
    return emit(
      AisetBootstrapOutcome.failed,
      read: probe.outcome,
      failure: AisetFailure(
        AisetErrorCode.noValidBackup,
        'The last-known-good candidate is not valid source '
            '(${error is Json5SourceException ? error.message : error.runtimeType}); '
            'NO_VALID_BACKUP, never a half-recovered session '
            '(SPEC.md amendment 11)',
      ),
      notes: [...baseNotes, AisetBootstrapNote.lkgCandidateInvalid],
    );
  }
  if (candidate.invalidOnDisk) {
    return emit(
      AisetBootstrapOutcome.failed,
      read: probe.outcome,
      failure: AisetFailure(
        AisetErrorCode.noValidBackup,
        'The last-known-good candidate is itself invalid for this descriptor '
            '(${_firstIssue(candidate)}); the result is NO_VALID_BACKUP, '
            'never a half-recovered session (SPEC.md amendment 11)',
      ),
      notes: [...baseNotes, AisetBootstrapNote.lkgCandidateInvalid],
    );
  }
  // The fallback is REPORTED to the host and NOT installed as
  // the authoritative state (LKG-01; amendment 10: a cache is
  // never an authoritative copy). No session opens over an
  // authoritative source that is still broken — a later pipeline
  // commit would then replace the invalid bytes, and that is the
  // storage owner's explicit restore command, not a bootstrap
  // side effect. The host gets the validated fallback snapshot
  // (`loadedFrom: 'lkg'`), the class of the original read
  // failure, and the owner's own commands for what happens next.
  //
  // The REPORTED snapshot is the pipeline's authorization projection
  // for the run's principal, exactly like the [AisetBootstrapOutcome.loaded]
  // snapshot (which arrives through `service.load`). The fallback
  // bytes are document DATA like any other read, so a principal without
  // the secret read permission may not receive a declared secret
  // verbatim from the recovery path while `load` redacts it
  // (finding R2-03; `SPEC.md` SEC-01 "on every surface"). The validity
  // decision above runs on the FULL candidate: a secret the principal may
  // not read is still a valid value for the descriptor, and the
  // projection never changes the outcome class.
  return emit(
    AisetBootstrapOutcome.recoveredFromLkg,
    read: probe.outcome,
    snapshot: authorizeSnapshotFor(service, candidate, bootstrap.principal),
    notes: [...baseNotes, AisetBootstrapNote.lkgFallbackReported],
  );
}

/// The probe read and its validation class, through the
/// service's normal load — never a parallel implementation
/// (`SPEC.md` amendments 11 and 14).
Future<_Probe> _loadClass(AisetService service, AisetBootstrap bootstrap) async {
  try {
    final snapshot =
        await service.load(bootstrap.documentId, principal: bootstrap.principal);
    if (snapshot.invalidOnDisk) {
      // Present-but-invalid: the text parsed and decoded,
      // and the descriptor's own validation rejected it (the
      // pipeline's `loadedFrom: 'invalid'` state). The bytes on
      // the source stand untouched; a seed is never written
      // over them (STO-05).
      return _Probe.classified(
        AisetStorageOutcome.presentInvalid,
        AisetFailure(
          AisetErrorCode.storageError,
          'The stored document violates its descriptor (${_firstIssue(snapshot)}); '
              'an invalid document is not an absent one and will not be '
              'seeded over (SPEC.md amendment 11)',
          detail: kAisetBootstrapInvalidOnSourceMarker,
        ),
        snapshot: snapshot,
      );
    }
    return _Probe.valid(snapshot);
  } on AisetFailure catch (failure) {
    // Amendment 11's four classes, read off the stable
    // codes of the port's established vocabulary:
    //  * `NOT_FOUND` from the adapter's read (the
    //    confirmed-absence answer of the memory store, the native
    //    file, both web adapters, the document_api profile and
    //    the host bridge) is the ONLY absent signal. The
    //    service throws the same code for an UNREGISTERED id,
    //    but that is unreachable here: this run registered its
    //    id immediately before the load, so a `NOT_FOUND` that
    //    reached this point came from the adapter's read;
    //  * `FORBIDDEN`/`UNAUTHORIZED`/`SECRET_ACCESS_DENIED` is
    //    forbidden — never absence;
    //  * every other stable code (`STORAGE_ERROR` with or
    //    without the invalid marker, `LOCK_TIMEOUT`,
    //    `PAYLOAD_TOO_LARGE`, `INTERNAL_ERROR`) classifies
    //    through [AisetStorageOutcome.ofFailure]:
    //    unavailable unless the source NAMED the corruption.
    final classified = AisetStorageOutcome.ofFailure(failure);
    return classified == AisetStorageOutcome.absent
        ? _Probe.absentFailure(failure)
        : _Probe.classified(classified, failure);
  } on Object catch (error) {
    // A [Json5SourceException] escaping the load is a
    // present-but-uninterpretable document — the INVALID
    // class, with the parser's own words as its reason. Any
    // other raw exception is outside the port contract and
    // classifies as UNAVAILABLE (`STORAGE_ERROR`), never as
    // absence: a bootstrap must not guess that a broken
    // backend means a fresh start (STO-05).
    if (error is Json5SourceException) {
      return _Probe.classified(
        AisetStorageOutcome.invalid,
        AisetFailure(
          AisetErrorCode.storageError,
          'The stored document is not valid source and cannot be loaded '
              '(${error.message}); invalid is not absent and is never seeded '
              'over (SPEC.md amendment 11)',
          detail: kAisetBootstrapInvalidOnSourceMarker,
        ),
      );
    }
    return _Probe.classified(
      AisetStorageOutcome.unavailable,
      AisetFailure(
        AisetErrorCode.storageError,
        'The storage adapter threw outside its contract '
            '(${error.runtimeType}); a failed read is unavailable, '
            'never absent (SPEC.md amendment 11, STO-05)',
      ),
    );
  }
}

/// The in-memory placeholder of [AisetBootstrapOutcome.startedEmpty]:
/// the pipeline's own [buildSnapshot] over the empty JSON5
/// object, with an EMPTY source revision because nothing is
/// stored to have one. [AisetSnapshot.loadedFrom] is `'empty'`
/// so no consumer mistakes it for a read document, and the
/// empty revision makes the pipeline's own revision gate answer
/// `REVISION_REQUIRED` on any write attempt until the document
/// really exists (amendment 11: nothing was written and nothing
/// may be smuggled in).
///
/// The snapshot-level validity reporting is SUPPRESSED for the
/// empty source (finding R2-08): amendment 11 makes "an absent
/// document" and "an invalid source" two of its four different
/// results, and the placeholder stands for the FIRST of them —
/// there is no document on disk to be invalid. So the
/// snapshot carries no validity issues and no invalid flags
/// (`loadedFrom: 'empty'`, `invalidOnDisk: false`); the unmet-required
/// facts ride in the OUTCOME notes only (`empty-document-not-stored`,
/// plus `seed-policy-denied` when a seed was refused), which is
/// the conservative reading the reviewer brief names. Downgrading the
/// reports to warnings was considered and rejected: amendment 26 gives
/// severity blocking meaning (an error fails validation), and a
/// warning for a state that is not a document defect
/// at all would mis-use that channel too. What MUST NOT
/// happen is the placeholder carrying `invalidOnDisk: true` — a
/// stage-3 editor branches on that flag and would show a
/// confirmed-absent first run as a corrupt document on disk.
///
/// Implementation: [buildSnapshot] marks a snapshot
/// `loadedFrom: 'invalid'`/`invalidOnDisk: true` whenever any issue
/// has error severity, and an EMPTY source under a descriptor with
/// required fields legitimately reports those `required` errors
/// (correct for a real read, which is exactly why the gate is
/// run and the report dropped for this source
/// instead of a second validator being written). The
/// placeholder therefore rebuilds the built snapshot with its
/// validity reports removed. Rebuilding rather than
/// mutating keeps the snapshot immutable; the secret-projection
/// reports the authorization step below adds are NOT validity
/// reports and survive.
///
/// The placeholder is REPORTED through the pipeline's authorization
/// projection, like every other snapshot surface. An empty document is
/// not an empty snapshot: resolving it fills in the descriptor's
/// defaults, so a secret member that declares a `default` would otherwise
/// hand that default VALUE verbatim to a principal `load` redacts
/// (finding R2-03b, same class as R2-03; `SPEC.md` SEC-01 "on every
/// surface"). The projection changes only what the caller may see —
/// the outcome class, the revision gate and the note below are untouched.
Future<AisetSnapshot> _emptySnapshot(
    AisetService service, AisetDocumentRegistration registration,
    Principal principal) async {
  final built = await buildSnapshot(
    registration: registration,
    sourceText: '{}',
    sourceRevision: '',
    activeTree: null,
    activeRevision: '',
    loadedFrom: 'empty',
    limits: service.limits,
    registryRevision: service.registryRevisionOf(registration),
  );
  // R2-08: an absent document is not an invalid one. The
  // snapshot-level validity spelling of the empty source is
  // corrected here, before the projection, so both the
  // result's snapshot and the session's are the same flag-free copy.
  final placeholder = built.invalidOnDisk
      ? AisetSnapshot(
          documentId: built.documentId,
          sourceText: built.sourceText,
          storedTree: built.storedTree,
          effectiveTree: built.effectiveTree,
          activeTree: built.activeTree,
          provenance: built.provenance,
          sourceRevision: built.sourceRevision,
          descriptorRevision: built.descriptorRevision,
          activeRevision: built.activeRevision,
          layersRevision: built.layersRevision,
          resolverRevision: built.resolverRevision,
          registryRevision: built.registryRevision,
          // No `issues:` argument on purpose: the empty default is
          // the suppression (R2-08). The `invalidOnDisk` and
          // `invalidReason` defaults are the absent document's spelling.
          loadedFrom: 'empty',
          rawSourceVisible: built.rawSourceVisible,
          document: built.document,
        )
      : built;
  return authorizeSnapshotFor(service, placeholder, principal);
}

/// The probe result: a usable snapshot, or the read class
/// with its failure.
class _Probe {
  const _Probe.valid(this.snapshot)
      : outcome = AisetStorageOutcome.presentValid,
        failure = null;
  const _Probe.classified(this.outcome, this.failure, {this.snapshot});
  const _Probe.absentFailure(this.failure)
      : outcome = AisetStorageOutcome.absent,
        snapshot = null;

  final AisetStorageOutcome outcome;
  final AisetSnapshot? snapshot;
  final AisetFailure? failure;
}

/// The first blocking issue's rule and pointer — never a
/// value (`SPEC.md` amendments 26 and 36).
String _firstIssue(AisetSnapshot snapshot) {
  for (final issue in snapshot.issues) {
    if (issue.severity == AisetSeverity.error) {
      return '${issue.rule} at ${issue.path.isEmpty ? '<root>' : issue.path}';
    }
  }
  return 'configuration is invalid';
}
