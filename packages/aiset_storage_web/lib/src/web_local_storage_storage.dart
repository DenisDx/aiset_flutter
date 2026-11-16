/// The `local`/`web_local_storage` adapter of `SPEC.md` amendment
/// 10: the document's JSON5 source text stored as one string in
/// browser localStorage.
///
/// Capability honesty is the whole design of this adapter
/// (`SPEC.md` amendments 10 and 11). The HTML storage
/// specification is explicit that localStorage offers no
/// locking: "authors are encouraged to assume that there is no
/// locking mechanism", and the read-increment-write sequence
/// between two same-origin windows is the specification's own
/// example of a lost update. That is precisely the port's
/// compare-and-swap pattern, so on this backend the port's CAS has
/// no atomic implementation, and the adapter declares
/// [AisetStorageCapabilities.conditionalWrite] `false` and
/// [AisetStorageCapabilities.crossContextConcurrency] `false` —
/// the profile the core's reference constant
/// [AisetStorageCapabilities.webLocalStorage] carries.
/// [compareAndSwap] still implements the strongest primitive
/// the platform does offer: a synchronous check-then-write that no
/// other JavaScript IN THIS DOCUMENT can interrupt (JS
/// run-to-completion). It promises nothing beyond that, and
/// the flags say so — the pipeline refuses to write through
/// this adapter unless the host registers it with
/// `allowSingleWriterStorage: true`, the explicitly limited mode
/// amendment 10 allows ("a legacy single-writer adapter is allowed
/// only as an explicitly limited mode that must not claim
/// concurrency protection").
///
/// The document lives under ONE key — no multi-key transaction
/// exists on this backend, so the source and its revision ride
/// together in the internal envelope (`envelope.dart`;
/// `SPEC.md` amendment 10: where source and revision need an atomic
/// update they are "stored as one consistent envelope").
/// Backup, history, LKG and change notifications are `false`: a
/// backup chain here would be several separate writes that cannot
/// rotate atomically, and building one would be exactly the
/// emulation amendment 11 forbids.
///
/// Storage-layout note: the key layout is OUR design (amendment 10
/// only demands that the key includes the app namespace and the
/// document id); no Python counterpart binds these keys.
library;

import 'dart:convert';

import 'package:aiset_core/aiset_core.dart';

import 'bindings/facade.dart' as bindings;
import 'envelope.dart';
import 'kv_backend.dart';

/// Bootstrap parameters of the `web_local_storage` mode
/// (`SPEC.md` amendment 11: the host passes the mode, namespace and
/// document id when the runtime is created).
final class AisetWebLocalStorageSettings {
  /// Creates a parameter set; every field has a documented default.
  const AisetWebLocalStorageSettings({
    this.limits = Limits.defaultProfile,
    this.onAudit,
  });

  /// The document size limit the adapter enforces over the
  /// source TEXT bytes (`SPEC.md` amendment 26: the storage
  /// adapters enforce it, not the value walk). The browser's own
  /// quota is a separate, later refusal the adapter maps to
  /// `AisetCommitStatus.rejected` — the two are never conflated.
  final Limits limits;

  /// The adapter's audit sink; see [AisetWebLocalStorageStorage.onAudit].
  final void Function(String name, Map<String, Object?> payload)? onAudit;
}

/// The localStorage adapter: the [AisetStorage] port over one
/// synchronous key-value slot.
///
/// Capabilities, each with the evidence behind it. The table is
/// pinned as data by `test/capabilities_test.dart`; the behavioral
/// tests pin the facts the flags state:
///
/// * `persistent: true` — localStorage outlives the document and
///   the browsing session by specification. It is still
///   browser-profile storage a user action clears (the privacy
///   note of amendment 10: clearing storage is not
///   impossible data loss, export is the backup path), which
///   [AisetStorageCapabilities.note] states plainly.
/// * `conditionalWrite: false` — the CAS's read-compare-write is
///   two platform operations and the HTML spec tells
///   same-origin windows to assume there is no locking between
///   them. `test/anti_inflation_test.dart` reproduces the lost
///   update against the fake — an adapter claiming `true`
///   would ship the very defect that test demonstrates.
/// * `crossContextConcurrency: false` — same reason one
///   level up: another tab of the same origin is another JavaScript
///   context the backend offers no coordination with.
/// * `sourcePreservation: true` — the text is stored verbatim
///   inside a JSON container string, and JSON round-trips every
///   UTF-16 code unit: the BOM character, CRLF pairs, astral
///   characters and the empty document come back byte-identical,
///   and the revision is the core's `sourceRevisionOfText` over
///   the text. Pinned by `test/round_trip_test.dart`.
/// * `backup: false`, `history: false`, `loadLkg: false` —
///   not emulated with extra keys (amendment 11); see the library doc.
/// * `changeNotifications: false` — this slice builds no subscription
///   to the platform's cross-document `storage` events; amendment 10
///   says plainly that a notification is not a lock, the delivery
///   semantics across agent clusters are deliberately
///   unspecified, and amendment 11 forbids imitating an
///   absent capability. External edits by another tab
///   are adopted by the host's explicit reread, exactly as in
///   the native-file mode.
/// * `validationAuthority: none` — the browser stores what it is
///   given; the library validates locally, which amendment 10 is
///   explicit is not server-side protection.
///
/// Single-writer rule (mirroring the native-file adapter's
/// one-adapter-per-document discipline): one document is owned by
/// one adapter instance in one browsing context, and the host MUST
/// NOT keep the same document open in two tabs through this mode.
/// The flags declare why: within one context the check-then-write
/// is uninterrupted, across contexts nothing coordinates it. For a
/// multi-window Web document, `web_indexed_db` is the backend
/// with a real transaction (`SPEC.md` amendment 10: full
/// concurrent-write mode only with proven CAS, otherwise the
/// documented restricted mode or IndexedDB).
final class AisetWebLocalStorageStorage implements AisetStorage {
  /// Opens the adapter for one document on the platform's
  /// localStorage.
  ///
  /// The storage key is `aiset/{namespace}/{documentId}`
  /// (DECISION(storage-key-layout): the layout is our design;
  /// what the amendment requires is that the key carries the app
  /// namespace and the document id). Availability is checked
  /// lazily on the first operation, never in the constructor: a
  /// storage access the platform blocks is a reportable storage
  /// error at the port, not a construction failure.
  factory AisetWebLocalStorageStorage.forDocument({
    required String namespace,
    required String documentId,
    AisetWebLocalStorageSettings settings = const AisetWebLocalStorageSettings(),
  }) {
    return AisetWebLocalStorageStorage.withBackend(
      backend: bindings.createLocalStorageBackend(),
      storageKey: webStorageKey(namespace: namespace, documentId: documentId),
      settings: settings,
    );
  }

  /// Opens the adapter over an injected backend. The browser build
  /// goes through [forDocument]; tests pass a fake with exactly the
  /// declared semantics of [AisetWebStorageBackend].
  AisetWebLocalStorageStorage.withBackend({
    required this.backend,
    required this.storageKey,
    this.settings = const AisetWebLocalStorageSettings(),
  })  : onAudit = settings.onAudit {
    if (storageKey.isEmpty) {
      throw AisetFailure(AisetErrorCode.badRequest, 'The storage key is empty');
    }
  }

  /// The full key this adapter reads and writes.
  final String storageKey;

  /// The bootstrap parameters of this adapter.
  final AisetWebLocalStorageSettings settings;

  /// The adapter's audit sink, taken from [settings]. Value-free
  /// payloads only: `quota_exceeded`, `corrupt_container`,
  /// `storage_failure`, `candidate_refused` (`SPEC.md` amendment 26:
  /// technical detail carries no secrets). The bootstrap of
  /// slice 2E-c wires it to the service's audit sink.
  final void Function(String name, Map<String, Object?> payload)? onAudit;

  /// The key-value backend this adapter reads and writes through: the
  /// platform localStorage in a browser build, a fake in tests.
  /// Public so a test or a host coordinating its own writes can
  /// reach the same backend (the way `aiset_storage_io` exposes its
  /// lock); ordinary hosts never touch it.
  final AisetWebStorageBackend backend;

  // -- the port ----------------------------------------------------------------

  @override
  AisetStorageCapabilities get capabilities {
    return const AisetStorageCapabilities(
      mode: StorageMode.local,
      persistent: true,
      // NOT provable on this backend: getItem and setItem are
      // separate operations and the HTML storage spec
      // tells authors to assume there is no locking. A lost update
      // between two same-origin tabs is reproducible — the
      // anti-inflation test does it against the fake — so an
      // adapter claiming `true` would be selling what the platform
      // does not give (`SPEC.md` amendment 11).
      conditionalWrite: false,
      // Nothing coordinates two browsing contexts here. The
      // in-document guarantee is JS run-to-completion, not a
      // cross-context lock; amendment 8 forbids selling an
      // in-context property as cross-context safety.
      crossContextConcurrency: false,
      // The text rides verbatim inside the envelope; the
      // round-trip test pins BOM-as-content, CRLF, astral and the
      // empty document.
      sourcePreservation: true,
      // A chain of separate setItem writes cannot rotate
      // atomically; building one would be emulation (amendment 11),
      // so the honest answer is: not here.
      backup: false,
      history: false,
      loadLkg: false,
      // See the class doc: storage events are cross-document
      // notifications, their delivery is unspecified, and a
      // notification is not a lock. This adapter subscribes to
      // nothing.
      changeNotifications: false,
      validationAuthority: ValidationAuthority.none,
      note: 'web_local_storage: one synchronous key; the check-then-write is '
          'atomic only within this document, another tab of the same origin '
          'can overwrite it (single-writer mode, no cross-tab coordination); '
          'blocked storage and quota are reported errors, never an absent '
          'document; no backup chain by design',
    );
  }

  /// Reads the envelope under [storageKey] and hands out its text
  /// and the revision persisted with it (verified against the text
  /// while decoding).
  ///
  /// The "no document" classes stay distinct (`SPEC.md` amendments
  /// 10 and 11, STO-05): a backend that is unavailable or a read
  /// that fails throws `STORAGE_ERROR`; a key that is not there
  /// throws `NOT_FOUND`; an unreadable envelope throws
  /// `STORAGE_ERROR` — corruption is a storage-side failure, never
  /// an absent document and never a raw platform exception (the
  /// A42c/A44 lesson of slice 2E-a); only a real, decodable
  /// envelope is a document. A stored text over
  /// [AisetWebLocalStorageSettings.limits] is `PAYLOAD_TOO_LARGE`,
  /// reported before the text is handed out.
  @override
  Future<AisetStoredDocument> read() async {
    final String? stored;
    try {
      stored = backend.getItem(storageKey);
    } on AisetWebStorageException catch (error) {
      throw _storageFailure('read', error);
    }
    if (stored == null) {
      throw AisetFailure(
        AisetErrorCode.notFound,
        'The document is not stored yet',
        detail: 'no value under the registered storage key',
      );
    }
    return _readResult(stored);
  }

  /// Writes the new envelope only if the stored envelope's revision
  /// is still [expectedRevision].
  ///
  /// The check and the write are one synchronous getItem→setItem
  /// pair, so no other JavaScript in THIS document can land between
  /// them; that is the whole guarantee and [capabilities] declares
  /// exactly that (`conditionalWrite: false`: the cross-context
  /// atomicity a port CAS properly means does not exist
  /// here — see the class doc).
  ///
  /// DECISION(cas-on-sync-kv): with `conditionalWrite: false` the
  /// port says an adapter "must answer
  /// UNSUPPORTED_CAPABILITY". The pipeline enforces the flag itself
  /// before it ever calls this method (the
  /// `allowSingleWriterStorage` gate of `AisetService`), so the
  /// refusal is not reachable from the pipeline through this
  /// method; implementing the strongest primitive the platform has
  /// is the useful behavior for the explicitly allowed
  /// single-writer mode, and a host that wants the plain platform
  /// refusal gets it from the pipeline's gate — pinned by
  /// `test/pipeline_integration_test.dart`.
  ///
  /// Outcomes: a blank expected revision is
  /// [AisetCommitStatus.rejected] with zero backend operations
  /// issued; an over-limit candidate is [AisetCommitStatus.rejected]
  /// before the backend is touched; a stale revision is
  /// [AisetCommitStatus.revisionConflict] with the stored value
  /// untouched; an absent document is [AisetCommitStatus.revisionConflict]
  /// too — the initial create is a separate command, see
  /// [createIfAbsent] (DECISION(port-contract-cas-absent), the
  /// native-file adapter's established reading: no non-empty
  /// expectation matches "no stored revision" and a durable adapter
  /// must not smuggle a create through CAS); a quota refusal is
  /// [AisetCommitStatus.rejected] with the previous value provably
  /// intact (`SPEC.md` amendment 11: quota never damages the
  /// previous version, and it is never an "absent document"); a
  /// corrupt stored envelope throws `STORAGE_ERROR` before any
  /// write; an unexplained setItem failure after a matching check
  /// is [AisetCommitStatus.uncertain] — the caller re-reads instead
  /// of repeating the write (amendment 8).
  @override
  Future<AisetCommitResult> compareAndSwap({
    required String expectedRevision,
    required String sourceText,
  }) async {
    if (expectedRevision.trim().isEmpty) {
      return const AisetCommitResult(
        AisetCommitStatus.rejected,
        detail: 'a conditional write requires the expected revision',
      );
    }
    final refusal = _candidateRefusal(sourceText);
    if (refusal != null) return refusal;

    final envelope = envelopeFor(sourceText);
    // Everything from here to the setItem is one synchronous turn:
    // no await between reading and writing, which is what makes the
    // sequence atomic WITHIN THIS DOCUMENT and nothing more.
    final String current;
    try {
      final read = backend.getItem(storageKey);
      if (read == null) {
        return const AisetCommitResult(
          AisetCommitStatus.revisionConflict,
          detail: 'the document does not exist yet; the initial create is the '
              'separate createIfAbsent command',
        );
      }
      current = read;
    } on AisetWebStorageException catch (error) {
      // A FAILED READ is a storage error, never an uncertain write
      // and never an "absent document" — the write phase never started
      // (`SPEC.md` amendment 11, STO-05).
      throw _storageFailure('read', error);
    }
    // A corrupt stored envelope throws STORAGE_ERROR here, before any
    // write (amendment 11: invalid is not absent, and a read
    // error never authorizes an overwrite).
    final stored = _decodeEnvelope(current);
    if (stored.revision != expectedRevision) {
      // Nothing is written: the key still holds exactly the
      // envelope [expectedRevision] was the revision of.
      return AisetCommitResult(
        AisetCommitStatus.revisionConflict,
        revision: stored.revision,
      );
    }
    try {
      backend.setItem(storageKey, envelope);
    } on AisetWebStorageException catch (error) {
      if (error.problem == AisetWebStorageProblem.quotaExceeded) {
        onAudit?.call('quota_exceeded', {'bytes': utf8.encode(sourceText).length});
        // setItem either stored the value or refused before
        // touching it (the HTML spec's QuotaExceededError steps):
        // the previous envelope provably survives, so this is a
        // refusal and not an uncertainty.
        return const AisetCommitResult(
          AisetCommitStatus.rejected,
          detail: 'the storage quota refused the write; the previous version is intact',
        );
      }
      // An unexplained write failure after a matching check: the
      // landing cannot be established. The caller re-reads
      // (amendment 8), never repeats blindly.
      return AisetCommitResult(
        AisetCommitStatus.uncertain,
        detail: error.problem.name,
      );
    }
    return AisetCommitResult(
      AisetCommitStatus.committed,
      revision: sourceRevisionOfText(sourceText),
    );
  }

  /// The create-if-absent port member of `SPEC.md` amendment 11
  /// ("Initial create uses create-if-absent or an equivalent so two
  /// launches do not overwrite each other"), implemented as the
  /// strongest primitive this backend offers: a synchronous
  /// check-then-create that no other JavaScript IN THIS DOCUMENT can
  /// interrupt.
  ///
  /// Returns [AisetCommitStatus.committed] with the new revision
  /// when the key was absent, or [AisetCommitStatus.alreadyExists]
  /// with the stored revision when a document already exists — a
  /// create never overwrites an existing document, so two
  /// launches inside one context leave the first committed text in
  /// place. Across tabs the same honest caveat as
  /// [compareAndSwap] applies (two contexts can both see
  /// "absent" and both create, the last write
  /// winning); [capabilities] declares that limit
  /// (`crossContextConcurrency: false`) and
  /// `test/anti_inflation_test.dart` reproduces the double-create,
  /// so nothing about this method oversells the platform.
  @override
  Future<AisetCommitResult> createIfAbsent(String sourceText) async {
    final refusal = _candidateRefusal(sourceText);
    if (refusal != null) return refusal;
    final String? existing;
    try {
      existing = backend.getItem(storageKey);
    } on AisetWebStorageException catch (error) {
      // A failed read is a storage error, never "absent"
      // (amendment 11, STO-05).
      throw _storageFailure('read', error);
    }
    if (existing != null) {
      // The document exists; a create does not replace it. The stored
      // revision is reported for the caller to re-sync, and a corrupt
      // existing envelope is the same `STORAGE_ERROR` class as
      // everywhere else.
      final stored = _decodeEnvelope(existing);
      return AisetCommitResult(
        AisetCommitStatus.alreadyExists,
        revision: stored.revision,
        detail: 'a document is already stored; a create never overwrites it',
      );
    }
    try {
      backend.setItem(storageKey, envelopeFor(sourceText));
    } on AisetWebStorageException catch (error) {
      if (error.problem == AisetWebStorageProblem.quotaExceeded) {
        return const AisetCommitResult(
          AisetCommitStatus.rejected,
          detail: 'the storage quota refused the initial create',
        );
      }
      throw _storageFailure('create', error);
    }
    return AisetCommitResult(
      AisetCommitStatus.committed,
      revision: sourceRevisionOfText(sourceText),
    );
  }

  // -- internals -----------------------------------------------------------------

  /// The candidate-side refusal shared with the IndexedDB
  /// adapter: the document limit, checked BEFORE any backend
  /// operation, so a refused candidate cannot damage the stored
  /// version (`SPEC.md` amendment 11).
  AisetCommitResult? _candidateRefusal(String sourceText) {
    final refusal = candidateRefusal(sourceText, settings.limits);
    if (refusal != null) {
      onAudit?.call('candidate_refused', {'detail': refusal.detail});
    }
    return refusal;
  }

  /// Decodes a stored envelope, turning every corruption class into
  /// the right [AisetFailure] and never letting the codec's exception
  /// escape (amendment 11's outcome discipline: a corrupt document is
  /// a reported storage error, not a crash, and not permission to
  /// write a seed over it). NO size gate here: the CAS
  /// comparison needs only the revision, exactly as the native-file
  /// adapter's locked read skips the read-path limit.
  AisetEnvelope _decodeEnvelope(String stored) {
    try {
      return decodeAisetEnvelope(stored);
    } on AisetEnvelopeException catch (error) {
      onAudit?.call('corrupt_container', {'reason': error.reason.name});
      throw AisetFailure(
        AisetErrorCode.storageError,
        'The stored value is not a readable document envelope',
        detail: error.reason.name,
      );
    }
  }

  /// The [read] result: decode via [_decodeEnvelope], then the
  /// document limit over the stored TEXT bytes — the same
  /// "limit before handing the text out" position the native-file
  /// adapter takes (`SPEC.md` amendment 26).
  AisetStoredDocument _readResult(String stored) {
    final envelope = _decodeEnvelope(stored);
    if (!textWithinLimit(envelope.sourceText, settings.limits)) {
      final size = utf8.encode(envelope.sourceText).length;
      throw AisetFailure(
        AisetErrorCode.payloadTooLarge,
        'The stored document exceeds the ${settings.limits.maxFileSize}-byte limit',
        detail: '$size bytes',
      );
    }
    return AisetStoredDocument(
      sourceText: envelope.sourceText,
      revision: envelope.revision,
      loadedFrom: 'web_local_storage',
      metadata: const {'storage': 'web_local_storage'},
    );
  }

  /// The [AisetFailure] for a backend problem: always
  /// `STORAGE_ERROR` at the port, with the problem class in
  /// the detail. An unavailable storage is never reported as an
  /// absent document (`SPEC.md` amendment 11, STO-05), and no raw
  /// platform exception escapes the adapter.
  AisetFailure _storageFailure(String operation, AisetWebStorageException error) {
    onAudit?.call('storage_failure', {'operation': operation, 'problem': error.problem.name});
    final what = error.problem == AisetWebStorageProblem.unavailable
        ? 'browser localStorage is not available to this context'
        : 'the storage operation failed';
    return AisetFailure(
      AisetErrorCode.storageError,
      'Unable to $operation the document: $what',
      detail: error.detail.isEmpty ? error.problem.name : error.detail,
    );
  }
}
