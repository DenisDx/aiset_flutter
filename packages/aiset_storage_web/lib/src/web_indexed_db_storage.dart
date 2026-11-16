/// The `local`/`web_indexed_db` adapter of `SPEC.md` amendment 10:
/// the document's JSON5 source text stored under one key in one
/// IndexedDB object store, with the port's compare-and-swap
/// executed INSIDE a single readwrite transaction — the real
/// difference from localStorage, and the only reason this adapter
/// may claim more than its sibling does.
///
/// The CAS mechanics, exactly (the code path is
/// [compareAndSwap] → [_writeConditionally];
/// `test/compare_and_swap_test.dart` interleaves two writers through
/// the fake's serialized transaction queue and pins the outcome):
///
/// 1. one readwrite transaction is started on the object store;
/// 2. `get(documentKey)` runs inside it and the decoded envelope's
///    revision is compared to the expected one — still inside the
///    transaction;
/// 3. on a match the `put` of the new envelope is issued ON THE SAME
///    transaction and the body returns
///    [AisetTransactionCommit]; on a mismatch, on an absent key (for
///    CAS), or on a corrupt stored envelope the body returns
///    [AisetTransactionRollback] (or throws) and the transaction
///    rolls back, so the refusal stores nothing;
/// 4. the method awaits the TRANSACTION's completion — the facade
///    hands the value back only after the commit — never a bare
///    request result followed by a fresh, out-of-transaction write.
///    A quota refusal at commit time rolls the whole transaction
///    back and the previous version is provably intact.
///
/// There is NO check-then-act across an await boundary OUTSIDE the
/// transaction: [_writeConditionally] reads, decides and writes
/// through the ONE [AisetWebTransaction] object its
/// body received, and the only await before the `put` is
/// that transaction's own `get`. The comparison and the write are
/// therefore ordered by the transaction itself, and within one
/// origin the backend SERIALIZES readwrite transactions per object
/// store: a second writer's transaction starts only after the first
/// has committed, and its `get` sees the committed value
/// — the stale writer is refused. That is `conditionalWrite: true`
/// AND `crossContextConcurrency: true` honestly: the per-origin
/// serialization of the platform does the work, not an in-isolate
/// mutex (the test proves the refusal through a SECOND adapter
/// instance over the same backend).
///
/// The envelope, the revision rule (`sourceRevisionOfText` over the
/// stored text), the distinct "no document" classes and the
/// quota-is-a-storage-side-outcome rule (`SPEC.md` amendment 26,
/// STO-05) are shared with the localStorage adapter via
/// `envelope.dart`; amendment 10's "no decode-encode reformatting"
/// is honored the same way: the text rides verbatim as one string.
///
/// Storage-layout note: the database/store/key layout is OUR design
/// (amendment 10 only demands the identity carry the app namespace
/// and the document id); no Python counterpart binds it.
library;

import 'dart:async';
import 'dart:convert';

import 'package:aiset_core/aiset_core.dart';

import 'bindings/facade.dart' as bindings;
import 'envelope.dart';
import 'object_store_backend.dart';

/// Bootstrap parameters of the `web_indexed_db` mode
/// (`SPEC.md` amendment 11: the host passes mode, namespace and
/// document id when the runtime is created; the identity-derived
/// names below are adapter internals).
final class AisetWebIndexedDbSettings {
  /// Creates a parameter set; every field has a documented default.
  const AisetWebIndexedDbSettings({
    this.limits = Limits.defaultProfile,
    this.onAudit,
  });

  /// The document size limit the adapter enforces over the source
  /// TEXT bytes (`SPEC.md` amendment 26; same reading as the
  /// localStorage adapter: the user's document is measured, the
  /// container is not). The backend's own quota is a separate
  /// refusal the adapter maps to [AisetCommitStatus.rejected].
  final Limits limits;

  /// The adapter's audit sink; see [AisetWebIndexedDbStorage.onAudit].
  final void Function(String name, Map<String, Object?> payload)? onAudit;
}

/// The IndexedDB adapter: the [AisetStorage] port over one object
/// store with single-transaction compare-and-swap.
///
/// Capabilities, each with the evidence behind it; the table is
/// pinned as data by `test/capabilities_test.dart` and the
/// behavioral facts by the CAS and round-trip tests:
///
/// * `persistent: true` — IndexedDB is durable origin storage that
///   outlives the document and the browsing session. Like every
///   browser backend it remains subject to a user clearing site data
///   and to platform storage-pressure eviction; the note states that
///   boundary instead of overselling "saved" (`SPEC.md` amendment 10:
///   clearing storage is not impossible data loss, export is
///   the backup path).
/// * `conditionalWrite: true` — the library doc's four-step
///   transaction IS the proof: check and write are ordered by one
///   readwrite transaction, and the same interleaved two-writer
///   scenario that the localStorage adapter LOSES (see
///   `test/anti_inflation_test.dart`) shows this adapter REFUSING
///   the stale writer with the stored value untouched.
/// * `crossContextConcurrency: true` — the guarantee rests on the
///   platform's serialization of readwrite transactions on one
///   object store across the WHOLE origin, other tabs included, not
///   on any in-isolate state of this adapter instance. The test
///   proves the refusal through a second, independent adapter
///   instance over the same backend; nothing about the CAS would
///   change if the second writer were another tab.
/// * `sourcePreservation: true` — the same envelope as the
///   localStorage adapter: the text is stored verbatim as one
///   string, and the revision is the core's `sourceRevisionOfText`
///   over it. `test/round_trip_test.dart` pins BOM-as-content,
///   CRLF, astral and the empty document through this adapter too.
/// * `backup: false`, `history: false`, `loadLkg: false` — one
///   document under one key is the whole layout of this slice. A
///   `.back`-equivalent chain in a browser store is a different
///   design and an amendment-11 product decision for the Web modes;
///   here the absent capability is surfaced, never emulated
///   (amendment 11).
/// * `changeNotifications: false` — cross-tab change events would
///   need BroadcastChannel or storage-event plumbing on top, and
///   none is built here. The concurrency promise is transactional,
///   so nothing depends on notifications, and amendment 10 says a
///   notification is not a lock in any case.
/// * `validationAuthority: none` — the browser stores what it is
///   given.
final class AisetWebIndexedDbStorage implements AisetStorage {
  /// Opens the adapter for one document on the platform's IndexedDB.
  ///
  /// The identity scheme: database `aiset/{namespace}`, object
  /// store `documents`, the document under the key equal to the
  /// [documentId] (DECISION(idb-identity-layout): our design, the
  /// amendment only requires the identity to carry the namespace and
  /// the document id; one store per app namespace keeps one
  /// transaction queue per app without multiplying databases).
  ///
  /// Opening is lazy: the first operation connects, so a platform
  /// without IndexedDB is a reportable storage error at the port,
  /// not a construction failure (the amendment's availability class).
  factory AisetWebIndexedDbStorage.forDocument({
    required String namespace,
    required String documentId,
    AisetWebIndexedDbSettings settings = const AisetWebIndexedDbSettings(),
  }) {
    final database = webStoreDatabaseName(namespace);
    return AisetWebIndexedDbStorage.withBackend(
      backend: bindings.createIndexedDbBackend(databaseName: database),
      documentKey: documentId,
      databaseName: database,
      settings: settings,
    );
  }

  /// Opens the adapter over an injected backend. The browser build
  /// goes through [forDocument]; tests pass a fake IndexedDB with
  /// exactly the declared semantics of [AisetWebStoreBackend].
  AisetWebIndexedDbStorage.withBackend({
    required this.backend,
    required this.documentKey,
    this.databaseName = '',
    this.settings = const AisetWebIndexedDbSettings(),
  })  : onAudit = settings.onAudit {
    if (documentKey.isEmpty) {
      throw AisetFailure(AisetErrorCode.badRequest, 'The document id is empty');
    }
  }

  /// The key of this document inside the adapter's object store.
  final String documentKey;

  /// The database the adapter opens (informational;
  /// [forDocument] derives it from the namespace).
  final String databaseName;

  /// The bootstrap parameters of this adapter.
  final AisetWebIndexedDbSettings settings;

  /// The adapter's audit sink, taken from [settings]. Value-free
  /// payloads only: `quota_exceeded`, `corrupt_container`,
  /// `store_failure`, `candidate_refused` (`SPEC.md` amendment 26).
  /// The bootstrap of slice 2E-c wires it to the service's audit
  /// sink.
  final void Function(String name, Map<String, Object?> payload)? onAudit;

  /// The object-store backend this adapter runs on: the platform
  /// IndexedDB in a browser build, a fake with the declared transaction
  /// semantics in tests. Public for the same reason and with the same
  /// caution as the native-file adapter's lock.
  final AisetWebStoreBackend backend;

  /// One connection facade, opened on first use and reused;
  /// concurrent operations share the facade, which serializes their
  /// transactions the way the platform does.
  AisetWebObjectStore? _store;
  Future<AisetWebObjectStore>? _opening;

  // -- the port ----------------------------------------------------------------

  @override
  AisetStorageCapabilities get capabilities {
    return const AisetStorageCapabilities(
      mode: StorageMode.local,
      persistent: true,
      // The check and the write are ordered inside ONE readwrite
      // transaction (library doc, steps 1-4); the interleaved
      // two-writer test proves the stale writer is refused and the
      // stored value untouched.
      conditionalWrite: true,
      // The guarantee rests on the backend's serialization of
      // readwrite transactions per object store across the WHOLE
      // origin — other tabs included — not on any in-isolate state
      // of this adapter instance; the test proves the refusal
      // through a second adapter instance.
      crossContextConcurrency: true,
      // Verbatim text in the shared envelope; the round-trip test
      // pins it through this adapter.
      sourcePreservation: true,
      // One key, one document: a chain design for browser storage
      // is a separate decision, and amendment 11 forbids imitating
      // one.
      backup: false,
      history: false,
      loadLkg: false,
      // No cross-tab event plumbing exists here; the concurrency
      // promise is transactional, so it needs none, and a
      // notification is not a lock anyway.
      changeNotifications: false,
      validationAuthority: ValidationAuthority.none,
      note: 'web_indexed_db: CAS inside one readwrite transaction; readwrite '
          'transactions on the store are serialized per origin, so stale '
          'cross-tab writers are refused; durable, subject to the user '
          'clearing site data and to platform storage-pressure eviction; '
          'blocked storage, quota and corruption are reported storage '
          'errors, never an absent document; no backup chain by design',
    );
  }

  /// Reads the envelope under [documentKey] in one single-request
  /// transaction and hands out its text and the revision persisted
  /// with it (verified against the text while decoding).
  ///
  /// The classes stay distinct (`SPEC.md` amendments 10 and 11,
  /// STO-05): the database unavailable or a failed read throws
  /// `STORAGE_ERROR`; the key not present throws `NOT_FOUND`; an
  /// unreadable envelope throws `STORAGE_ERROR` — the A42c/A44
  /// lesson of slice 2E-a applied to the Web backend: an undecodable
  /// stored value is an outcome, never a raw exception, and never
  /// an "absent document" that would authorize a seed overwrite. A
  /// stored text over [AisetWebIndexedDbSettings.limits] is
  /// `PAYLOAD_TOO_LARGE`.
  @override
  Future<AisetStoredDocument> read() async {
    final String? stored;
    try {
      stored = await (await _storeFacade()).get(documentKey);
    } on AisetWebStoreException catch (error) {
      throw _storeFailure('read', error);
    }
    if (stored == null) {
      throw AisetFailure(
        AisetErrorCode.notFound,
        'The document is not stored yet',
        detail: 'no value under the registered document key',
      );
    }
    return _decodeOrReport(stored);
  }

  /// Writes the new envelope only if the stored revision is still
  /// [expectedRevision] — with the check and the write ordered
  /// INSIDE one readwrite transaction, see the library doc.
  ///
  /// Outcomes and their reasoning:
  ///
  /// * blank expected revision → [AisetCommitStatus.rejected] before
  ///   any transaction starts (the port's precondition complaint,
  ///   same as the native-file adapter);
  /// * over-limit candidate → [AisetCommitStatus.rejected] before any
  ///   transaction starts (`SPEC.md` amendment 11: a refused
  ///   candidate must not damage the previous version);
  /// * key absent → [AisetCommitStatus.revisionConflict], transaction
  ///   rolled back, nothing written (DECISION(port-contract-cas-absent),
  ///   the native-file adapter's established reading; the initial
  ///   create is [createIfAbsent]);
  /// * revision mismatch → [AisetCommitStatus.revisionConflict] with
  ///   the stored revision reported; the transaction is rolled back,
  ///   so the refusal stores nothing;
  /// * corrupt stored envelope → the transaction rolls back and
  ///   `STORAGE_ERROR` is thrown: a write cannot be conditioned on a
  ///   revision the container will not honestly give, and
  ///   overwriting corrupt bytes is the bootstrap's
  ///   confirmed-absence decision, not the adapter's (amendment 11);
  /// * quota at commit time → [AisetCommitStatus.rejected] with the
  ///   previous version provably intact, because the refusal rolls
  ///   the WHOLE transaction back (amendment 11: quota never
  ///   damages the previous version; amendment 26, STO-05: quota is
  ///   a storage-side outcome, never an "absent document");
  /// * any other transaction failure → [AisetCommitStatus.uncertain]:
  ///   the commit point is the transaction's completion and until it
  ///   is seen the adapter cannot tell whether the write landed —
  ///   the caller re-reads (amendment 8), never repeats blindly.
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
    return _writeConditionally(
      sourceText: sourceText,
      decide: (current) {
        // Runs INSIDE the transaction. `current` is the raw stored
        // envelope; decoding it is the codec's job and
        // a corrupt container throws out of here into the
        // shared rollback path.
        final stored = decodeAisetEnvelope(current!);
        if (stored.revision != expectedRevision) {
          // The refusal path, inside the transaction: the body asks
          // for a rollback, so the stale candidate stores nothing
          // and the current value stays exactly as it is.
          return AisetCommitResult(
            AisetCommitStatus.revisionConflict,
            revision: stored.revision,
          );
        }
        return null; // the expectation matches; write and commit
      },
      onAbsent: () => const AisetCommitResult(
        AisetCommitStatus.revisionConflict,
        detail: 'the document does not exist yet; the initial create is the '
            'separate createIfAbsent command',
      ),
    );
  }

  /// The create-if-absent port member of `SPEC.md` amendment 11, with
  /// the same transaction mechanics as [compareAndSwap]: the
  /// exists-check and the create write run inside ONE readwrite
  /// transaction, so two launches in one context cannot both create,
  /// and across tabs the serialized transaction decides the race —
  /// exactly one create commits.
  ///
  /// Returns [AisetCommitStatus.committed] with the new revision
  /// when the key was absent, or [AisetCommitStatus.alreadyExists]
  /// with the stored revision when a document exists — a create
  /// never overwrites an existing document, and the loser of the race
  /// is handed the winner's revision so both launches converge.
  @override
  Future<AisetCommitResult> createIfAbsent(String sourceText) async {
    final refusal = _candidateRefusal(sourceText);
    if (refusal != null) return refusal;
    return _writeConditionally(
      sourceText: sourceText,
      decide: (current) {
        final stored = decodeAisetEnvelope(current!);
        return AisetCommitResult(
          AisetCommitStatus.alreadyExists,
          revision: stored.revision,
          detail: 'a document is already stored; a create never overwrites it',
        );
      },
      onAbsent: null, // absent is exactly what a create writes over
    );
  }

  // -- internals -----------------------------------------------------------------

  /// The shared single-transaction write of [compareAndSwap] and
  /// [createIfAbsent].
  ///
  /// [decide] receives the current stored envelope (guaranteed
  /// non-null when [onAbsent] is `null`) and answers either the
  /// refusal to report — then the transaction is rolled
  /// back and NOTHING lands — or `null` meaning "the
  /// precondition holds: put the new envelope and commit". A
  /// throw from [decide] (a corrupt container, the
  /// codec's exception) also rolls back and propagates.
  ///
  /// The refusal shape — "stores nothing" — is a property of the
  /// operation order inside ONE transaction that the backend
  /// serializes per origin, which is what
  /// `conditionalWrite: true` and `crossContextConcurrency: true`
  /// in [capabilities] mean. The awaiting happens ONLY
  /// on the transaction's own requests; there is no
  /// check-then-act across a non-transaction await anywhere on
  /// this path.
  Future<AisetCommitResult> _writeConditionally({
    required String sourceText,
    required AisetCommitResult? Function(String? currentEnvelope) decide,
    required AisetCommitResult? Function()? onAbsent,
  }) async {
    final envelope = envelopeFor(sourceText);
    final AisetWebObjectStore store;
    try {
      store = await _storeFacade();
    } on AisetWebStoreException catch (error) {
      throw _storeFailure('open', error);
    }
    try {
      return await store.runReadWrite((transaction) async {
        final String? current;
        try {
          current = await transaction.get(documentKey);
        } on AisetWebStoreException catch (error) {
          // A read failure is never "absent" (amendment 11,
          // STO-05). Throwing from the body rolls the transaction
          // back; the failure reaches the caller unchanged.
          throw _storeFailure('read', error);
        }
        final AisetCommitResult? refusal;
        if (current == null) {
          final absent = onAbsent;
          if (absent != null) {
            // CAS over an absent document: no non-empty
            // expectation matches "no stored revision".
            refusal = absent();
          } else {
            // createIfAbsent: absence is exactly what the
            // create writes.
            refusal = null;
          }
        } else {
          try {
            refusal = decide(current);
          } on AisetEnvelopeException catch (error) {
            // A corrupt stored envelope is a storage-side failure
            // (amendment 11: absent, invalid and failed stay
            // distinct). The transaction rolls back so no write can
            // land on top of bytes the adapter will not interpret,
            // and the caller gets `STORAGE_ERROR`.
            onAudit?.call('corrupt_container', {'reason': error.reason.name});
            throw AisetFailure(
              AisetErrorCode.storageError,
              'The stored value is not a readable document envelope',
              detail: error.reason.name,
            );
          }
        }
        if (refusal != null) {
          return AisetTransactionRollback(refusal);
        }
        await transaction.put(documentKey, envelope);
        // The commit value is reported only after the commit
        // completes; a commit failure replaces it with the matching
        // backend exception.
        return AisetTransactionCommit(
          AisetCommitResult(
            AisetCommitStatus.committed,
            revision: sourceRevisionOfText(sourceText),
          ),
        );
      });
    } on AisetWebStoreException catch (error) {
      return _commitOutcomeFor(error, sourceText: sourceText);
    }
  }

  /// Maps a backend failure at/after the transaction boundary onto
  /// the port's commit outcome — conservatively, the way amendment 8
  /// demands (uncertain when the landing cannot be established;
  /// rejected only where the refusal provably stores nothing).
  AisetCommitResult _commitOutcomeFor(AisetWebStoreException error,
      {required String sourceText}) {
    switch (error.problem) {
      case AisetWebStoreProblem.quotaExceeded:
        onAudit?.call('quota_exceeded', {'bytes': utf8.encode(sourceText).length});
        // The quota refusal rolled the whole transaction back: the
        // previous version provably survives (amendment 11).
        return const AisetCommitResult(
          AisetCommitStatus.rejected,
          detail: 'the storage quota refused the commit; the transaction rolled '
              'back and the previous version is intact',
        );
      case AisetWebStoreProblem.unavailable:
      case AisetWebStoreProblem.aborted:
      case AisetWebStoreProblem.failure:
        // The store went unreachable or the transaction rolled back
        // for a reason this classification has no finer name for.
        // Whether the write landed cannot be established from here:
        // the honest class is the one that forces a re-read
        // (amendment 8) — never "absent", never a silent success.
        return AisetCommitResult(
          AisetCommitStatus.uncertain,
          detail: error.detail.isEmpty ? error.problem.name : error.detail,
        );
    }
  }

  /// The candidate-side refusal shared with the localStorage adapter
  /// (`envelope.dart`): the document limit, checked BEFORE any
  /// transaction starts, so a refused candidate cannot touch the
  /// stored version (`SPEC.md` amendment 11).
  AisetCommitResult? _candidateRefusal(String sourceText) {
    final refusal = candidateRefusal(sourceText, settings.limits);
    if (refusal != null) {
      onAudit?.call('candidate_refused', {'detail': refusal.detail});
    }
    return refusal;
  }

  /// The lazy, single-flight connection facade. Two concurrent
  /// operations share one open attempt; a failed open is not cached,
  /// so a later operation retries (a transiently blocked storage is
  /// retried by the host, while an unavailable one keeps failing with
  /// the same honest `STORAGE_ERROR` class).
  Future<AisetWebObjectStore> _storeFacade() {
    final existing = _store;
    if (existing != null) return Future.value(existing);
    return _opening ??= backend.open().then((store) {
      _store = store;
      _opening = null;
      return store;
    }, onError: (Object error, StackTrace stack) {
      _opening = null;
      Error.throwWithStackTrace(error, stack);
    });
  }

  /// Decodes a stored envelope into the port's read result.
  /// Corruption is `STORAGE_ERROR`, the limit is
  /// `PAYLOAD_TOO_LARGE`, never a raw exception and never an
  /// "absent document" (`SPEC.md` amendments 10 and 11).
  AisetStoredDocument _decodeOrReport(String stored) {
    final AisetEnvelope envelope;
    try {
      envelope = decodeAisetEnvelope(stored);
    } on AisetEnvelopeException catch (error) {
      onAudit?.call('corrupt_container', {'reason': error.reason.name});
      throw AisetFailure(
        AisetErrorCode.storageError,
        'The stored value is not a readable document envelope',
        detail: error.reason.name,
      );
    }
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
      loadedFrom: 'web_indexed_db',
      metadata: const {'storage': 'web_indexed_db'},
    );
  }

  /// The [AisetFailure] for a backend problem at the port: always
  /// `STORAGE_ERROR`, with the problem class in the detail. An
  /// unavailable database is never reported as an absent document
  /// (`SPEC.md` amendment 11, STO-05), and no raw platform exception
  /// escapes the adapter.
  AisetFailure _storeFailure(String operation, AisetWebStoreException error) {
    onAudit?.call('store_failure', {'operation': operation, 'problem': error.problem.name});
    final what = error.problem == AisetWebStoreProblem.unavailable
        ? 'IndexedDB is not available to this context'
        : 'the object store operation failed';
    return AisetFailure(
      AisetErrorCode.storageError,
      'Unable to $operation the document: $what',
      detail: error.detail.isEmpty ? error.problem.name : error.detail,
    );
  }
}
