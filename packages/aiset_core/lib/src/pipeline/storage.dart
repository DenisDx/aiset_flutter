part of 'pipeline.dart';

/// The mode a document is stored in (`SPEC.md` amendment 10).
///
/// Exactly one mode and one authoritative source per document. A
/// cache, an effective snapshot and a draft are never additional
/// authoritative copies, and the memory store is not a fourth
/// persistent user mode.
enum StorageMode {
  /// The document lives on a remote backend, read and saved by that
  /// backend through an API.
  remoteApi('remote_api'),

  /// The document lives in a host-defined place, read and saved by the host
  /// through an adapter it provides.
  hostApi('host_api'),

  /// The document lives in file or persistent device/browser storage, read and
  /// saved by a built-in adapter.
  local('local'),

  /// Ephemeral storage for tests and temporary documents. Declared
  /// non-persistent so no UI can present it as a saved place.
  memory('memory');

  const StorageMode(this.label);

  /// The wire spelling.
  final String label;

  /// The mode named by [label], or `null` for an unknown name.
  static StorageMode? tryParse(String label) {
    for (final mode in StorageMode.values) {
      if (mode.label == label) return mode;
    }
    return null;
  }
}

/// What a storage adapter can actually guarantee
/// (`SPEC.md` amendments 10 and 11).
///
/// A missing capability is reported as missing and never
/// emulated: an adapter that has no conditional write says so, and the
/// pipeline then refuses to claim multi-writer safety rather than
/// pretending a read-then-write pair is one.
final class AisetStorageCapabilities {
  /// Creates a capability set.
  const AisetStorageCapabilities({
    required this.mode,
    required this.persistent,
    required this.conditionalWrite,
    required this.crossContextConcurrency,
    required this.sourcePreservation,
    required this.backup,
    required this.history,
    required this.loadLkg,
    required this.changeNotifications,
    this.validationAuthority = ValidationAuthority.descriptor,
    this.supportsOpaque = false,
    this.note = '',
  });

  /// The declared mode of this adapter.
  final StorageMode mode;

  /// Whether the data survives the process.
  final bool persistent;

  /// Whether the adapter offers an atomic conditional write
  /// (compare-and-swap). Without it, no concurrent-write promise
  /// may be made.
  final bool conditionalWrite;

  /// Whether that CAS holds across tabs, isolates or processes, as
  /// opposed to a mutex inside one isolate.
  final bool crossContextConcurrency;

  /// Whether the adapter stores the original source text rather than a
  /// decoded-and-re-encoded map.
  final bool sourcePreservation;

  /// Whether a backup chain is kept.
  final bool backup;

  /// Whether the adapter exposes an edit history.
  final bool history;

  /// Whether a last known good version can be loaded.
  final bool loadLkg;

  /// Whether the adapter notifies about external edits. A
  /// notification is not a lock.
  final bool changeNotifications;

  /// How much of the validation this backend performs.
  final ValidationAuthority validationAuthority;

  /// Whether this adapter also implements [AisetOpaqueStorage], i.e.
  /// whether it can store and hand back a byte blob the pipeline never
  /// parses (`spec_aiset_extensions.md` A-P6).
  ///
  /// The default is false, so an adapter that has not opted in says so,
  /// and an opaque registration backed by such an adapter is refused
  /// rather than quietly routed through the text port. This flag — not
  /// [validationAuthority], which several text adapters already report as
  /// [ValidationAuthority.none] — is what tells an opaque-capable
  /// store apart.
  final bool supportsOpaque;

  /// A short, value-free note about a limitation, shown by the UI
  /// instead of a silent downgrade.
  final String note;

  /// The capability set of a Web localStorage adapter: persistent
  /// per browser profile, single-key writes only, no transaction
  /// across keys, no cross-tab coordination, and no
  /// promise that a lost update cannot happen
  /// (`SPEC.md` amendment 10).
  static const AisetStorageCapabilities webLocalStorage =
      AisetStorageCapabilities(
    mode: StorageMode.local,
    persistent: true,
    conditionalWrite: false,
    crossContextConcurrency: false,
    sourcePreservation: true,
    backup: false,
    history: false,
    loadLkg: false,
    changeNotifications: false,
    validationAuthority: ValidationAuthority.none,
    note: 'localStorage: single-writer, no cross-tab coordination',
  );

  @override
  String toString() =>
      'AisetStorageCapabilities(${mode.label}, persistent: $persistent, '
      'cas: $conditionalWrite, crossContext: $crossContextConcurrency)';
}

/// How much validation a remote or host backend performs
/// (`SPEC.md` amendment 10).
///
/// Local validation is not protection of the backend against an arbitrary
/// client. A backend that performs no descriptor validation must say
/// so; it must not be presented as full `aiset_service` compatibility.
enum ValidationAuthority {
  /// The backend runs the same descriptor validation, so its
  /// acceptance is authoritative.
  descriptor('descriptor'),

  /// The backend only checks the schema of its own
  /// document API.
  structural('structural'),

  /// The backend stores whatever it is given. The library validates
  /// locally and says plainly that this is not server-side
  /// protection.
  none('none');

  const ValidationAuthority(this.label);

  /// The wire spelling.
  final String label;
}

/// One read result: source text, revision and the permitted
/// metadata (`SPEC.md` amendment 10).
final class AisetStoredDocument {
  /// Creates a read result.
  const AisetStoredDocument({
    required this.sourceText,
    required this.revision,
    this.loadedFrom = 'file',
    this.metadata = const {},
  });

  /// The stored source text, verbatim.
  final String sourceText;

  /// The revision the adapter computed for those bytes.
  final String revision;

  /// Where it came from: the adapter's precise load token,
  /// e.g. `file`, `memory`, `web_local_storage`, `web_indexed_db`,
  /// `remote`, `host`, or `lkg` for an adopted fallback read.
  /// This is per-load provenance, NOT the capabilities' coarse
  /// storage category `StorageMode.label`; the pipeline copies it
  /// verbatim onto the snapshot so the token is
  /// stable for a backend across every load path
  /// (DECISION(loaded-from-precise-token)).
  final String loadedFrom;

  /// Permitted metadata. Physical secret paths are never part of it
  /// (`SPEC.md` amendment 10).
  final Map<String, Object?> metadata;

  @override
  String toString() => 'AisetStoredDocument(@ $revision, $loadedFrom)';
}

/// The answer to a conditional write or an initial create
/// (`SPEC.md` amendments 10 and 11).
enum AisetCommitStatus {
  /// The bytes are stored.
  committed('committed'),

  /// The expected revision no longer matches. Nothing was written.
  revisionConflict('revision_conflict'),

  /// The adapter refused the write on policy or capacity grounds. Nothing was
  /// written.
  rejected('rejected'),

  /// The adapter cannot tell whether the write landed. The caller must
  /// re-read the state, never repeat the write
  /// (`SPEC.md` amendment 8).
  uncertain('uncertain'),

  /// A create found the document already there, so nothing was written and
  /// [AisetCommitResult.revision] is the revision of the EXISTING text
  /// (`SPEC.md` amendment 11: create-if-absent).
  ///
  /// This is NOT a [revisionConflict]: there is no expectation the
  /// stored value disagrees with, and a caller that confuses the two
  /// would treat a converged first launch as a failure.
  alreadyExists('already_exists');

  const AisetCommitStatus(this.label);

  /// The wire spelling.
  final String label;
}

/// The outcome of one [AisetStorage.compareAndSwap] or one
/// [AisetStorage.createIfAbsent].
final class AisetCommitResult {
  /// Creates a commit outcome.
  const AisetCommitResult(this.status, {this.revision, this.report, this.detail = ''});

  /// The status of the attempt: four outcomes for a conditional
  /// write, and [AisetCommitStatus.alreadyExists] in addition for
  /// an initial create.
  final AisetCommitStatus status;

  /// The revision now stored, when it can be established.
  final String? revision;

  /// The store's own report, with its retry and backup detail.
  final CommitReport? report;

  /// A short technical reason for [AisetCommitStatus.rejected].
  final String detail;

  /// Whether the bytes are confirmed stored.
  bool get isCommitted => status == AisetCommitStatus.committed;

  @override
  String toString() => 'AisetCommitResult(${status.label}, $revision)';
}

/// The storage port the pipeline writes through
/// (`SPEC.md` amendments 10 and 14).
///
/// This is the minimal host contract, and the same port is what
/// the built-in local adapters and the remote profiles
/// implement (slice 2E): the pipeline never knows which.
/// Semantics, not names, are the mandatory part of the
/// contract:
///
/// * [read] returns the stored source text and the revision the adapter
///   computed for those bytes. A failure to reach the
///   store is a thrown [AisetFailure] with `STORAGE_ERROR`, never an
///   empty document — an unavailable backend is not an absent
///   document (`SPEC.md` amendments 10 and 11, STO-05).
/// * [compareAndSwap] writes [sourceText] only if the stored revision is
///   still [expectedRevision], and reports one of the four
///   outcomes. An adapter that cannot do this must declare
///   `conditionalWrite: false` and answer
///   `UNSUPPORTED_CAPABILITY`.
/// * [createIfAbsent] stores the initial text only while the
///   document is absent, so that two first launches converge on one
///   document instead of overwriting each other
///   (`SPEC.md` amendment 11). It is a plain port member with no
///   capability flag of its own: a backend whose create cannot be atomic
///   across contexts says so through
///   [AisetStorageCapabilities.crossContextConcurrency] and its
///   [AisetStorageCapabilities.note], exactly as the `web_local_storage`
///   adapter does.
/// * [capabilities] is the truth about what the adapter can
///   promise.
abstract interface class AisetStorage {
  /// The declared guarantees of this adapter.
  AisetStorageCapabilities get capabilities;

  /// Reads the current source text and revision.
  Future<AisetStoredDocument> read();

  /// Writes [sourceText] if the stored revision is still [expectedRevision].
  Future<AisetCommitResult> compareAndSwap({
    required String expectedRevision,
    required String sourceText,
  });

  /// Stores [sourceText] as the document's initial text, but ONLY if the
  /// document is currently absent; the initial create of
  /// `SPEC.md` amendment 11 ("Initial create uses create-if-absent or an
  /// equivalent so two launches do not overwrite each other"). The text is
  /// never merged or reformatted: the adapter stores these bytes
  /// verbatim, the same bytes [read] later hands back.
  ///
  /// Outcomes:
  ///
  /// * [AisetCommitStatus.committed] — the document was absent and these
  ///   bytes are now stored, with [AisetCommitResult.revision] the
  ///   revision of [sourceText].
  /// * [AisetCommitStatus.alreadyExists] — a document is stored, these
  ///   bytes were NOT written, and [AisetCommitResult.revision] is the
  ///   revision of the EXISTING text so both racing launches converge on
  ///   it: neither clobbers the other, and the caller re-reads and
  ///   adopts what won.
  /// * [AisetCommitStatus.rejected] and [AisetCommitStatus.uncertain] where
  ///   the backend reports them — a policy or capacity refusal
  ///   (which leaves the previous state intact), and a landing that
  ///   cannot be established (which forces a re-read, never a
  ///   repeated write, `SPEC.md` amendment 8).
  ///
  /// A document that exists but cannot be interpreted is corruption, not
  /// absence: [createIfAbsent] throws `STORAGE_ERROR` rather than answering
  /// absent and letting a seed overwrite bytes the adapter will not
  /// interpret (`SPEC.md` amendment 11). A backend that cannot be
  /// reached at all likewise throws `STORAGE_ERROR`: an unavailable
  /// store is never an absent document (STO-05).
  Future<AisetCommitResult> createIfAbsent(String sourceText);
}

/// One opaque read result: the exact stored bytes and the revision
/// computed over them (`spec_aiset_extensions.md` A-P6).
///
/// The parallel of [AisetStoredDocument] for a body the pipeline never
/// interprets. There is no text field on purpose: arbitrary bytes
/// (an encrypted vault blob included) cannot be carried losslessly in a
/// Dart `String`, and any conversion would be a parse the
/// A-P6 contract forbids.
final class AisetOpaqueDocument {
  /// Creates an opaque read result.
  const AisetOpaqueDocument({
    required this.bytes,
    required this.revision,
    this.loadedFrom = 'file',
    this.metadata = const {},
  });

  /// The stored bytes, verbatim: the adapter neither decodes nor
  /// re-encodes them.
  final List<int> bytes;

  /// The revision the adapter computed for those bytes, with
  /// [sourceRevisionOfBytes] in the built-in adapters so an opaque
  /// revision and a text revision of the same bytes agree.
  final String revision;

  /// Where it came from, the same per-load provenance token as
  /// [AisetStoredDocument.loadedFrom] and NOT the coarse
  /// [StorageMode] the capabilities declare.
  final String loadedFrom;

  /// Permitted metadata. Physical secret paths are never part of it
  /// (`SPEC.md` amendment 10).
  final Map<String, Object?> metadata;

  @override
  String toString() => 'AisetOpaqueDocument(@ $revision, $loadedFrom)';
}

/// The byte port an opaque document writes and reads through
/// (`spec_aiset_extensions.md` A-P6: "its bytes are not parsed or
/// validated by aiset").
///
/// This is deliberately a SEPARATE interface rather than more members on
/// [AisetStorage]: a text adapter gains nothing by it, and the capability
/// [AisetStorageCapabilities.supportsOpaque] says honestly whether an
/// adapter implements it. An opaque document has no schema, so
/// [AisetStorageCapabilities.validationAuthority] is
/// [ValidationAuthority.none] for its store: the library checks size and
/// the revision protocol and NOTHING else, and never presents a
/// partial check as validation.
///
/// The semantics mirror [AisetStorage] exactly, one level
/// down (the same words apply with bytes for text):
///
/// * [readBytes] returns the stored bytes and the revision computed for
///   them. A document that is not stored throws `NOT_FOUND`; a store that
///   cannot be reached throws `STORAGE_ERROR` — an unavailable backend is
///   never an absent document (STO-05).
/// * [compareAndSwapBytes] writes only while the stored revision is still
///   [expectedRevision] and reports [AisetCommitStatus.revisionConflict]
///   or [AisetCommitStatus.rejected] without touching a byte. An ABSENT
///   document has no revision to match, so a DURABLE adapter must
///   answer [AisetCommitStatus.revisionConflict] (or its equivalent
///   refusal) and never seed the blob on a CAS onto absence —
///   the initial create is [createIfAbsentBytes]. Seeding on
///   absence is acceptable only for an in-isolate test
///   double, and [AisetMemoryOpaqueStorage] documents exactly
///   that posture.
/// * [createIfAbsentBytes] stores the initial blob only while the document is
///   absent, reporting [AisetCommitStatus.alreadyExists] with the EXISTING
///   revision otherwise, exactly as [AisetStorage.createIfAbsent].
/// * [capabilities] is the truth about what the adapter can promise, and
///   must declare `supportsOpaque: true`.
///
/// Every write enforces [Limits.maxFileSize] before anything is stored; a
/// blob over the limit is refused and the previous state stays intact.
abstract interface class AisetOpaqueStorage {
  /// The declared guarantees of this adapter, `supportsOpaque: true` included.
  AisetStorageCapabilities get capabilities;

  /// Reads the current bytes and revision.
  Future<AisetOpaqueDocument> readBytes();

  /// Writes [bytes] if the stored revision is still [expectedRevision].
  ///
  /// An absent document has no revision to match: a durable
  /// adapter must answer [AisetCommitStatus.revisionConflict]
  /// (or its equivalent refusal), never seed — see the
  /// bullet on this interface for the full rule and the
  /// test-double exception.
  Future<AisetCommitResult> compareAndSwapBytes({
    required String expectedRevision,
    required List<int> bytes,
  });

  /// Stores [bytes] as the document's initial blob, but ONLY if the
  /// document is currently absent. The bytes are never interpreted:
  /// whatever is handed here is what [readBytes] later returns,
  /// byte for byte.
  Future<AisetCommitResult> createIfAbsentBytes(List<int> bytes);
}
