part of 'bootstrap.dart';

/// The outcome class of one bootstrap run (`SPEC.md`
/// amendment 11: "An absent document, an invalid source, a forbidden
/// access and a network or storage failure are four
/// different results" — this enum, together with
/// [AisetStorageOutcome], is that separation in the return
/// value).
///
/// [AisetBootstrapResult.outcome] is set on every
/// returned result; [AisetBootstrapResult.run] itself
/// never throws for a class below, so a caller that ignores
/// exceptions still cannot mistake one class for another.
enum AisetBootstrapOutcome {
  /// A valid document was read, registered and
  /// loaded: [AisetBootstrapResult.session] is usable.
  /// This is the ordinary case and is DISTINCT from
  /// [recoveredFromLkg] (amendment 11, LKG-01: a fallback is
  /// reported, not folded into a plain load).
  loaded('loaded'),

  /// The source CONFIRMED the document absent and the provided
  /// seed text was created through the port's `createIfAbsent`
  /// (`SPEC.md` amendment 11: the initial create is
  /// create-if-absent, so two launches cannot overwrite each other).
  /// The session is usable and holds the seed's bytes (or the
  /// racing winner's — see [AisetBootstrapNote.createConverged]).
  seeded('seeded'),

  /// The source confirmed the document absent and NO seed text
  /// was provided (or the seed policy forbade creating): the
  /// session is registered and usable over an
  /// in-memory EMPTY document, and NOTHING was written to the
  /// authoritative source. An eventual first write is the
  /// ordinary pipeline write, revision-checked against the
  /// real stored state by [AisetService.reread].
  startedEmpty('started_empty'),

  /// The current source was invalid (present but not
  /// loadable per amendment 11) and the app-wired
  /// [AisetLastKnownGoodLoader] seam — consulted only because the
  /// adapter's capabilities promise `loadLkg` — answered a
  /// version that validates. The invalid current
  /// source was NOT overwritten (LKG-01). No session is
  /// opened: the authoritative source is still the broken
  /// document, and presenting a service over the
  /// fallback would hand out a snapshot of bytes that
  /// are not the stored document (amendment 10: the cache
  /// is never an authoritative copy). The recovered
  /// document is on [AisetBootstrapResult.snapshot] for the host to
  /// inspect, export or restore through the storage
  /// owner's own declared commands.
  recoveredFromLkg('recovered_from_lkg'),

  /// The parameters were rejected before any storage call: an
  /// empty document id, a delivered adapter whose declared mode is
  /// not the chosen one, a seed text that is not JSON5 source, or a
  /// descriptor that does not compile. `read` is `null`
  /// in the result: the read never happened —
  /// this is the observable STO-06 proof.
  invalidParameters('invalid_parameters'),

  /// The source confirmed absence, a seed was provided and the
  /// create was refused by the backend's nature, not its
  /// mood: the `aiset_service` profile answers
  /// `UNSUPPORTED_CAPABILITY` (no create route exists over the
  /// HTTP API and an absent document is indistinguishable from
  /// an unreadable one — the A45 finding in `aiset_remote`), and a
  /// host without an atomic create refuses honestly through
  /// `aiset_storage_host`. The seed was NOT written and no
  /// blind write was attempted; first-run creation must be done
  /// out of band or through a source whose create is
  /// expressible.
  firstRunBlocked('first_run_blocked'),

  /// The run ended without a usable session for a
  /// source-state reason: the source was unavailable or
  /// forbidden (surfaced as ITSELF, never as absence —
  /// STO-05), the current source was invalid and the fallback
  /// produced nothing valid (`NO_VALID_BACKUP`),
  /// or a write/create outcome could not be
  /// established. [AisetBootstrapResult.failure] names the
  /// stable code.
  failed('failed');

  const AisetBootstrapOutcome(this.label);

  /// The stable wire spelling.
  final String label;
}

/// The outcome class of the probe read itself —
/// the amendment-11 table as a value
/// (`SPEC.md` amendment 11: "absent, invalid, forbidden, failure"; a
/// present document splits into its valid and invalid halves).
enum AisetStorageOutcome {
  /// A document is stored, parses, and validates
  /// against the descriptor.
  presentValid('present_valid'),

  /// A document is stored and parses, but the descriptor
  /// validation rejects it. Invalid is not
  /// absent: a seed is never written over it (STO-05), and the
  /// LKG policy of amendment 11 applies.
  presentInvalid('present_invalid'),

  /// The source CONFIRMS that nothing is stored — the only
  /// outcome a seed may act on.
  absent('absent'),

  /// A document is stored but the source reports it as
  /// uninterpretable (a corrupt envelope, undecodable
  /// bytes): the adapter's own `STORAGE_ERROR` naming the
  /// corruption. Invalid is not absent, and the LKG
  /// policy applies.
  invalid('invalid'),

  /// The access is refused at the source: `FORBIDDEN`,
  /// `UNAUTHORIZED` or `SECRET_ACCESS_DENIED` from the
  /// adapter, or the host's explicit
  /// forbidden answer. A refusal is not absence.
  forbidden('forbidden'),

  /// The source could not be reached or failed internally:
  /// `STORAGE_ERROR`, `LOCK_TIMEOUT`, `PAYLOAD_TOO_LARGE`,
  /// or a raw exception from outside the port contract.
  /// Never reported as absent (STO-05) and never
  /// seeded over.
  unavailable('unavailable');

  const AisetStorageOutcome(this.label);

  /// The stable wire spelling.
  final String label;

  /// The read class a thrown [failure] belongs to, by its stable
  /// code (`SPEC.md` amendments 11 and 26; the port's established
  /// vocabulary).
  ///
  /// The invalid-vs-unavailable refinement over the
  /// shared `STORAGE_ERROR` code is opt-in through
  /// [kAisetBootstrapInvalidOnSourceMarker] in the failure detail;
  /// without the marker a storage error classifies as [unavailable] —
  /// the safe direction, because the LKG policy
  /// must not be triggered by a guess about WHY the
  /// backend broke.
  factory AisetStorageOutcome.ofFailure(AisetFailure failure) {
    switch (failure.code) {
      case AisetErrorCode.notFound:
        return AisetStorageOutcome.absent;
      case AisetErrorCode.forbidden:
      case AisetErrorCode.secretAccessDenied:
      case AisetErrorCode.unauthorized:
        return AisetStorageOutcome.forbidden;
      case AisetErrorCode.storageError:
        return (failure.detail ?? '').contains(kAisetBootstrapInvalidOnSourceMarker)
            ? AisetStorageOutcome.invalid
            : AisetStorageOutcome.unavailable;
      default:
        return AisetStorageOutcome.unavailable;
    }
  }
}

/// The detail token that classifies a `STORAGE_ERROR` read
/// failure as [AisetStorageOutcome.invalid] instead of
/// [AisetStorageOutcome.unavailable].
///
/// The port has one code for "the read did not give me
/// a document because the storage broke", and
/// amendment 11 needs "corrupt document" apart from "unreachable
/// backend" because only the first has an LKG policy.
/// An adapter that CAN make the distinction puts this token in the
/// `detail` of the [AisetFailure] it throws from
/// [AisetStorage.read] for a stored-but-uninterpretable document
/// (the host bridge does; a corrupt-envelope adapter may).
/// Matched case-sensitively against the detail only, and
/// never quoted back as anything but a classification input.
const String kAisetBootstrapInvalidOnSourceMarker = 'invalid-on-source';

/// The handle a completed bootstrap run hands back: the
/// service the document is registered in, its registration and the
/// snapshot the initial load built.
///
/// This is the same [AisetService] the editor and every later
/// write go through — the bootstrap opens no parallel access path
/// (`SPEC.md` amendment 10's one authoritative source, amendment 14's
/// one public API). [snapshot] is the four-view snapshot of
/// amendment 2.
final class AisetBootstrapSession {
  /// Wraps the [service], its [registration], the loaded
  /// [snapshot] and the [principal] the run used.
  AisetBootstrapSession({
    required this.service,
    required this.registration,
    required this.snapshot,
    required this.principal,
  });

  /// The service the document is registered in.
  final AisetService service;

  /// The registration the document was installed under.
  final AisetDocumentRegistration registration;

  /// The snapshot the initial load produced.
  final AisetSnapshot snapshot;

  /// The principal the bootstrap run used; reads and writes
  /// through [service] take it explicitly.
  final Principal principal;

  /// The document id, as a convenience.
  String get documentId => registration.documentId;

  /// Re-reads the authoritative source through the pipeline and
  /// adopts a valid external edit (`SPEC.md` amendment 11:
  /// the reread is the load-boundary event; an app with a
  /// backup-chain adapter re-arms its once-per-session rotation at
  /// this point through the owner's own API).
  Future<AisetSnapshot> reread() =>
      service.reread(registration.documentId, principal: principal);

  @override
  String toString() =>
      'AisetBootstrapSession(${registration.documentId}, @ ${snapshot.sourceRevision})';
}

/// The value of one bootstrap run: what happened, in which
/// class, at what revision, with which capabilities, plus the
/// human-readable one-liner the amendment 11
/// "reported to the host" duty needs.
///
/// The summary is built ONLY from the stable vocabularies
/// ([AisetBootstrapOutcome], [AisetStorageOutcome],
/// [AisetCommitStatus] labels and stable error codes) plus the
/// parameters' own document id and mode label — never
/// a filesystem path, an endpoint address or a configured value
/// (`SPEC.md` amendments 26 and 36; acceptance SEC-02).
final class AisetBootstrapResult {
  /// Builds a result. The bootstrap factories set every
  /// field; the constructor is public so a host can fabricate a
  /// result in its own tests.
  AisetBootstrapResult({
    required this.outcome,
    required this.mode,
    required this.documentId,
    required this.capabilities,
    required this.summary,
    this.readOutcome,
    this.revision,
    this.descriptorRevision,
    this.session,
    this.snapshot,
    this.failure,
    this.notes = const [],
  });

  /// The outcome class of the whole run.
  final AisetBootstrapOutcome outcome;

  /// The outcome class of the probe read the run acted on.
  /// `null` exactly when the read never happened
  /// ([AisetBootstrapOutcome.invalidParameters]) — the observable
  /// STO-06 proof.
  final AisetStorageOutcome? readOutcome;

  /// The storage mode the parameters selected.
  final StorageMode mode;

  /// The document id the parameters named.
  final String documentId;

  /// The capability snapshot of the chosen adapter — what
  /// the host and the UI may promise from this source, verbatim
  /// as the adapter declared them (`SPEC.md` amendment 11:
  /// the UI explains the limitation from these flags; nothing here
  /// inflates them).
  final AisetStorageCapabilities capabilities;

  /// The revision of the document the run ends on, when
  /// there is one: the adapter's opaque token, never a locally
  /// computed guess.
  final String? revision;

  /// The revision of the compiled descriptor the document
  /// was validated against, when the descriptor compiled.
  final String? descriptorRevision;

  /// The human-readable one-liner, in stable vocabulary
  /// (class doc).
  final String summary;

  /// The usable session, for the completed classes
  /// [AisetBootstrapOutcome.loaded], [AisetBootstrapOutcome.seeded]
  /// and [AisetBootstrapOutcome.startedEmpty]. `null` for every
  /// other class, INCLUDING
  /// [AisetBootstrapOutcome.recoveredFromLkg] — a fallback over a
  /// still-invalid authoritative source is reported, not
  /// silently operated on.
  ///
  /// For [AisetBootstrapOutcome.startedEmpty] the session is
  /// registered over the in-memory empty PLACEHOLDER,
  /// not over a read document: its snapshot says
  /// `loadedFrom: 'empty'` with an empty source revision and
  /// `invalidOnDisk: false` (an absent source is not an invalid one,
  /// finding R2-08), and it is reported through the same authorization
  /// projection every other snapshot surface goes through, so a secret
  /// the descriptor defaults is not handed to a principal that
  /// may not read it (finding R2-03b).
  final AisetBootstrapSession? session;

  /// The snapshot: the session's for a completed class — the
  /// `startedEmpty` session's is the projected placeholder described on
  /// [session], not a read document —; for
  /// [AisetBootstrapOutcome.recoveredFromLkg] the recovered
  /// (validated) fallback document, labeled `loadedFrom: 'lkg'`;
  /// `null` otherwise.
  final AisetSnapshot? snapshot;

  /// The structured failure for a non-completed class, with its
  /// stable code (`SPEC.md` amendment 26).
  final AisetFailure? failure;

  /// Stable-vocabulary notes about the run's edges
  /// ([AisetBootstrapNote]); values-free by construction.
  final List<String> notes;

  /// Whether the run reached a usable editing state:
  /// [AisetBootstrapSession] is non-`null`.
  bool get isUsable => session != null;

  /// The summary sentence for one outcome class, in stable
  /// vocabulary only: the class, the read class, the mode label
  /// and the parameters' own document id — never a filesystem
  /// path, an endpoint address or a configured value
  /// (`SPEC.md` amendments 26 and 36; acceptance SEC-02). A stable
  /// error code is appended by the emitter, in brackets.
  static String summaryOf(
    AisetBootstrapOutcome outcome,
    AisetStorageOutcome? read,
    StorageMode mode,
    String documentId,
  ) {
    final readPart = read == null ? '' : ', read: ${read.label}';
    return switch (outcome) {
      AisetBootstrapOutcome.loaded =>
        'document "$documentId" loaded from ${mode.label}$readPart',
      AisetBootstrapOutcome.seeded =>
        'document "$documentId" seeded on ${mode.label}: the source confirmed '
            'absence and the initial text was created with create-if-absent',
      AisetBootstrapOutcome.startedEmpty =>
        'document "$documentId" started empty on ${mode.label}: the source '
            'confirmed absence and nothing was written to the authoritative '
            'source',
      AisetBootstrapOutcome.recoveredFromLkg =>
        'document "$documentId" on ${mode.label} is invalid on the source; the '
            'last known good version was loaded and reported as a '
            'fallback, and the invalid source was not overwritten',
      AisetBootstrapOutcome.invalidParameters =>
        'bootstrap parameters rejected for document "$documentId"; no storage '
            'call was made',
      AisetBootstrapOutcome.firstRunBlocked =>
        'document "$documentId" is confirmed absent on ${mode.label} and a '
            'seed was provided, but this source cannot create a first '
            'document; the seed was not written and the source state was not '
            'modified — create the document out of band or use a source whose '
            'create-if-absent is atomic',
      AisetBootstrapOutcome.failed =>
        'document "$documentId" could not be loaded from ${mode.label}$readPart; '
            'the source state was not modified and no seed was written',
    };
  }

  @override
  String toString() => 'AisetBootstrapResult(${outcome.label}, '
      '${readOutcome?.label ?? 'no-read'}, $documentId)';
}

/// The stable note names of [AisetBootstrapResult.notes]. A note
/// records an edge of the run the outcome class alone does not
/// carry; it never names a path, an endpoint or a value.
abstract final class AisetBootstrapNote {
  /// The run had no last-known-good seam to consult: the
  /// capabilities promised no `loadLkg`, or the app wired no
  /// [AisetBootstrap.lastKnownGood] (amendment 11: a backend without
  /// a backup gets no LKG promise from a local cache).
  static const String lkgNotConsulted = 'lkg-not-consulted';

  /// The seam answered, but the fallback candidate is itself
  /// invalid for this descriptor: the run ends
  /// `NO_VALID_BACKUP` and the invalid source stands untouched.
  static const String lkgCandidateInvalid = 'lkg-candidate-invalid';

  /// The create found the document already stored (the
  /// port's `already_exists`): a racing launch won and this run
  /// adopted the winner's bytes; neither clobbered the other.
  static const String createConverged = 'create-converged';

  /// The create outcome could not be established; the state was
  /// RE-READ instead of the create repeated (amendment 8).
  static const String createUncertainRechecked = 'create-uncertain-rechecked';

  /// A seed text was given but the seed policy forbids the
  /// initial create; the run answered [AisetBootstrapOutcome.startedEmpty].
  static const String seedPolicyDenied = 'seed-policy-denied';

  /// The run was asked for [AisetBootstrapOutcome.startedEmpty]
  /// and could not persist the empty in-memory document on
  /// later writes without care: kept for the host's
  /// diagnostics only.
  static const String emptyNotStored = 'empty-document-not-stored';

  /// The declared remote profile could not be
  /// cross-checked against the adapter's capabilities note because the
  /// note names no profile; the delivered adapter's mode check
  /// still passed.
  static const String remoteProfileUnverified = 'remote-profile-unverified';

  /// An LKG fallback was loaded, validated and REPORTED to
  /// the host; the invalid current source was not
  /// overwritten and no session opened over it (LKG-01).
  static const String lkgFallbackReported = 'lkg-fallback-reported';
}

