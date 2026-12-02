part of 'bootstrap.dart';

/// The initial-create policy of the bootstrap (`SPEC.md`
/// amendment 11: "Seed or defaults are written only on a
/// confirmed absence with an ALLOWED initial-create policy").
///
/// The policy is DATA, never a callback. A policy
/// invoked as "may we seed?" would have to be
/// consulted with the document in hand — and amendment 11 fixes the
/// order the other way: the source and its policy are
/// decided from the parameters BEFORE the main config is read
/// (acceptance STO-06). A host whose seed decision depends on
/// document CONTENT makes that decision in its own
/// connection-choice storage or onboarding layer (amendment 11
/// names those and assigns the method to the host) and
/// passes the resulting [AisetBootstrap.seedText] here — or none.
final class AisetSeedPolicy {
  /// The default policy: a first-run create is allowed, and
  /// will still be performed only through the port's
  /// `createIfAbsent` over a CONFIRMED absence.
  const AisetSeedPolicy({this.allowInitialCreate = true});

  /// A policy that never writes an initial document: a
  /// confirmed absence starts the session empty even when seed text
  /// is available.
  const AisetSeedPolicy.noCreate() : allowInitialCreate = false;

  /// Whether the bootstrap may create the document at
  /// all when — and only when — the source confirms it absent.
  final bool allowInitialCreate;

  @override
  String toString() => 'AisetSeedPolicy(allowInitialCreate: $allowInitialCreate)';
}

/// The last-known-good seam: a call that returns the
/// storage owner's newest valid backup version, or throws a
/// failure whose stable code is `NO_VALID_BACKUP`.
///
/// The core cannot name the owner's type: the native-file
/// adapter's chain is `AisetBackupChain.loadLkg` in
/// `aiset_storage_io` and the `aiset_service` profile's LKG
/// load is a method of `aiset_remote` — both have exactly
/// this shape (a bare reference to either would be a
/// circular package dependency). The app wires the seam from the
/// adapter it chose; the adapter's
/// [AisetStorageCapabilities.loadLkg] flag says whether consulting
/// it is a promise or a lie.
///
/// `SPEC.md` amendment 11 binds the seam's use: "load and
/// loadLkg are separate calls", a fallback "is
/// reported to the host and MUST NOT overwrite an invalid current
/// source", and "with no valid backup the result is
/// `NO_VALID_BACKUP`". The bootstrap consults the seam ONLY
/// when the chosen adapter's capabilities declare `loadLkg`:
/// a remote or host backend without a backup gets no
/// LKG promise from a local non-authoritative cache.
typedef AisetLastKnownGoodLoader = Future<AisetStoredDocument> Function();

/// The parameters of one bootstrap run (`SPEC.md`
/// amendment 11: "bootstrap parameters are passed by the host when
/// the runtime is created: storage mode, document ID,
/// namespace, path or endpoint, credential references, and
/// required descriptor references").
///
/// Everything here is a PARAMETER: the run reads no
/// process environment, no `.env` file, no platform
/// channel and no config of its own to decide anything
/// — the same rule the resolver of slice 2B enforces
/// behaviorally and by a source scan. Resolving WHERE the
/// bootstrap parameters come from is the host's job, and
/// amendment 11 demands the host document that
/// method; the bootstrap consumes the decision, it never
/// re-derives it from the document.
///
/// The bootstrap is explicitly NOT a second independent
/// store of functional settings: it holds its parameters
/// for one run and persists nothing of its own.
final class AisetBootstrap {
  /// Builds the run from its parameters. Nothing is
  /// validated or read yet — the checks run inside
  /// [run], before the first storage call, and
  /// constructing this object has no I/O at all.
  AisetBootstrap({
    required this.source,
    required this.documentId,
    required this.principal,
    required this.descriptorSource,
    this.seedText,
    this.seedPolicy = const AisetSeedPolicy(),
    this.lastKnownGood,
    this.resolver = const Resolver(),
    this.typedefSources = const [],
    this.fragments = const [],
    this.layers = const [],
    this.allowSingleWriterStorage = false,
    this.limits = Limits.defaultProfile,
    this.service,
    this.audit,
    this.onAuditSinkFailure,
  });

  /// The chosen source: the mode plus the constructed adapter
  /// (`SPEC.md` amendment 10's one mode and one authoritative source
  /// per document).
  final AisetBootstrapSource source;

  /// The document id to register the document under. A
  /// user-facing identifier, never a physical path (the allowlist
  /// rule of `SPEC.md` amendment 2: a client addresses a registered
  /// id).
  final String documentId;

  /// The actor the initial load runs as. It must hold at least
  /// [AisetPermission.readEffective] for a load to succeed;
  /// anything less is surfaced as the pipeline's own
  /// `FORBIDDEN` — a refusal, never an absent document.
  final Principal principal;

  /// The descriptor source text the document is validated
  /// against (`SPEC.md` amendments 5 and 11's initial-load
  /// step: parse, resolve and validate against the CHOSEN
  /// descriptor).
  final String descriptorSource;

  /// The seed text: the JSON5 source the initial create stores
  /// when — ONLY when — the source confirms the document is
  /// absent and [seedPolicy] allows the create. Stored verbatim,
  /// never merged or reformatted (amendment 11). It must parse
  /// as JSON5/template source — checked from the PARAMETERS,
  /// before the read.
  final String? seedText;

  /// Whether an initial create is allowed at all.
  final AisetSeedPolicy seedPolicy;

  /// The storage owner's last-known-good seam, wired by the app
  /// from the adapter that declares it. `null` means the run
  /// has no fallback to consult, whatever the host believes
  /// the backend can do.
  final AisetLastKnownGoodLoader? lastKnownGood;

  /// The injected value layers for the document
  /// (`SPEC.md` amendment 6). Like slice 2B there is NO
  /// process-environment default: the [Resolver] constructor
  /// takes only injected maps, and the bootstrap's own default is
  /// the empty [Resolver].
  final Resolver resolver;

  /// The typedef sources the descriptor is compiled from.
  final List<String> typedefSources;

  /// The descriptor fragments mounted into it.
  final List<DescriptorFragment> fragments;

  /// The mounted data layers of the registration
  /// (`SPEC.md` amendment 7), highest precedence first.
  final List<MountLayer> layers;

  /// Whether the host explicitly accepted an adapter whose
  /// capabilities declare no conditional write (`SPEC.md`
  /// amendment 10's documented limited single-writer mode).
  /// Forwarded verbatim to the [AisetDocumentRegistration];
  /// the pipeline's gate is what enforces it, unchanged by the
  /// bootstrap.
  final bool allowSingleWriterStorage;

  /// The resource limits for the service this run creates
  /// (`SPEC.md` amendment 26). When [service] is given, that
  /// service's own limits rule and this value is ignored.
  final Limits limits;

  /// An existing service to register the document in — how a
  /// host bootstraps several documents into one runtime.
  /// `null` means the run creates its own [AisetService]
  /// (which does not make bootstrap a second settings store:
  /// it holds nothing past the run).
  final AisetService? service;

  /// The audit sink for the service this run creates;
  /// ignored when [service] is given (its sink is its own).
  /// The bootstrap's own audit events carry the document id,
  /// the outcome labels and stable codes — never paths or values
  /// (`SPEC.md` amendments 26 and 36).
  final AuditSink? audit;

  /// The value-free diagnostic for a sink that threw
  /// (`proposal_1.md` item 3), used for this run's own `bootstrap`
  /// record and passed to the [AisetService] this run creates (so it is
  /// ignored, exactly as [audit] is, when [service] is given — that
  /// service carries its own hook). See [AuditSinkFailureListener]: the
  /// dropped payload is never handed to it.
  final AuditSinkFailureListener? onAuditSinkFailure;

  /// Executes amendment 11's order exactly. It NEVER
  /// throws for an outcome in the amendment's classes: a parameter
  /// rejection, a confirmed absence, an invalid source, a
  /// refusal and an unavailable backend all come back as
  /// an [AisetBootstrapResult] whose [AisetBootstrapOutcome] names
  /// the class. See the library doc for the order.
  Future<AisetBootstrapResult> run() => runAisetBootstrap(this);
}
