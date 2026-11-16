part of 'bootstrap.dart';

/// The document's storage mode, decided by PARAMETERS before
/// anything is read (`SPEC.md` amendments 10 and 11, acceptance
/// STO-06).
///
/// The bootstrap does NOT construct backends: the app builds the
/// concrete adapter (a file store, a browser store, a
/// remote profile, a host bridge) and hands it in through one of
/// the variants below. The variant names the mode; the
/// bootstrap checks that the delivered adapter agrees with it
/// ([AisetStorageCapabilities.mode]) and refuses a mismatch
/// rather than quietly using the wrong place (amendment 10: "the
/// backend is chosen explicitly, with no hidden
/// substitution").
///
/// The mode selector is TYPED, not a string: an unknown or
/// misspelled mode cannot reach the run at all — the
/// compiler rejects it before any storage could be
/// touched. A host that receives the mode as launch
/// configuration maps the string to a variant FIRST (its own
/// connection-choice storage or onboarding — amendment 11
/// assigns that decision to the host), and the mapping error is a
/// parameter error, not a read.
sealed class AisetBootstrapSource {
  /// The union is closed: the three modes of amendment 10 plus
  /// the ephemeral test store.
  const AisetBootstrapSource();

  /// The mode this source selects.
  StorageMode get mode;

  /// The adapter the source delivers, constructed by the app.
  AisetStorage get storage;
}

/// `local`: the document is in a built-in local backend the app
/// constructed — native file, private app storage, browser
/// localStorage or IndexedDB (`SPEC.md` amendment 10). The
/// adapter's own capabilities decide what the initial load may
/// promise; the io adapter's backup chain is wired
/// through [AisetBootstrap.lastKnownGood] if the app wants the
/// LKG policy to have a seam to consult.
final class AisetBootstrapSourceLocal extends AisetBootstrapSource {
  /// Delivers the constructed local [storage].
  const AisetBootstrapSourceLocal(this.storage);

  @override
  final AisetStorage storage;

  @override
  StorageMode get mode => StorageMode.local;
}

/// The two `remote_api` profiles of `SPEC.md` amendment 10.
enum AisetRemoteProfile {
  /// The backend provides aiset operations, tree, validation,
  /// revisions and apply. Its `createIfAbsent` refuses with
  /// `UNSUPPORTED_CAPABILITY`: the HTTP API has no create route
  /// and an absent document answers the same
  /// `STORAGE_ERROR` an unreadable one does (the A45 finding,
  /// `aiset_remote`). A first run on this profile therefore
  /// never gets that far: the absent document reads
  /// as UNAVAILABLE, so the bootstrap reports
  /// [AisetBootstrapOutcome.failed] and sends one read and
  /// zero creates. A seed is still never applied by a
  /// blind write.
  aisetService('aiset_service'),

  /// The backend provides source JSON5, a revision and a
  /// conditional save of the full candidate while the library
  /// builds and validates locally. Create-if-absent is
  /// expressible atomically (`If-None-Match: *`).
  documentApi('document_api');

  const AisetRemoteProfile(this.label);

  /// The wire spelling.
  final String label;
}

/// `remote_api`: the document is on a remote backend,
/// read and saved by that backend through its API. The
/// adapter is one of the `aiset_remote` profiles
/// (or any [AisetStorage] declaring [StorageMode.remoteApi]).
///
/// [profile] is the host's DECLARATION of which profile the
/// delivered adapter speaks. The bootstrap never detects a
/// profile by reading the document (STO-06); it uses the
/// declaration ONLY as a parameter-level consistency cross-check
/// of the adapter's self-description: a note that names
/// the OTHER profile is a rejected mismatch, and a
/// note that names neither is accepted with the
/// [AisetBootstrapNote.remoteProfileUnverified] note, because a
/// host may wrap a profile adapter in its own object.
final class AisetBootstrapSourceRemoteApi extends AisetBootstrapSource {
  /// Delivers the constructed profile adapter, declaring which
  /// [profile] it speaks.
  const AisetBootstrapSourceRemoteApi(this.storage, {required this.profile});

  @override
  final AisetStorage storage;

  /// The profile the parameters declare.
  final AisetRemoteProfile profile;

  @override
  StorageMode get mode => StorageMode.remoteApi;
}

/// `host_api`: the document lives in a host-defined place and the
/// host gave an adapter OBJECT — amendment 11 verbatim: "For
/// `host_api` an adapter object is passed, not JSON containing
/// executable code". The object is normally an
/// `aiset_storage_host` `AisetHostBridgeStorage` over the host's
/// `AisetHostStorage`; this core accepts any [AisetStorage]
/// declaring [StorageMode.hostApi] so it stays free of the host
/// package dependency (the host bridge is the adapter
/// that satisfies this source).
final class AisetBootstrapSourceHostApi extends AisetBootstrapSource {
  /// Delivers the host's bridge as [storage].
  const AisetBootstrapSourceHostApi(this.storage);

  @override
  final AisetStorage storage;

  @override
  StorageMode get mode => StorageMode.hostApi;
}

/// `memory`: the ephemeral store, for temporary documents and
/// tests — never presented as a saved place, because its
/// capabilities say `persistent: false` (amendment 10).
final class AisetBootstrapSourceMemory extends AisetBootstrapSource {
  /// Delivers the constructed [storage], usually an
  /// [AisetMemoryStorage].
  const AisetBootstrapSourceMemory(this.storage);

  @override
  final AisetStorage storage;

  @override
  StorageMode get mode => StorageMode.memory;
}
