/// The `host_api` bridge: [AisetStorage] over the host's
/// [AisetHostStorage] (`SPEC.md` amendment 10, slice 2E-c2).
///
/// The translation is deliberately thin: a port call becomes one
/// host call and the host's answer becomes the port's
/// answer. What the bridge guarantees on top:
///
/// * It opens no files and talks to no backend of its own —
///   the host object is the whole world (STO-03: no direct aiset access
///   to host files).
/// * It caches nothing as authoritative. The host's place is the
///   one authoritative source (amendment 10); every port
///   read goes to the host.
/// * It invents no revisions. The host's tokens are opaque
///   strings that travel unchanged: host token → port
///   revision → pipeline candidate → `expectedRevision` → host. A
///   present answer with an empty token is a contract violation
///   reported as `STORAGE_ERROR`, never a locally
///   computed hash.
/// * It upgrades no capability. [capabilities] copies the host's flags
///   verbatim (only [AisetStorageCapabilities.mode] is the
///   bridge's own, `host_api` by definition); a host claiming no
///   conditional write stays a no-conditional-write adapter, and the
///   pipeline's single-writer gate then applies exactly as it does for
///   the `web_local_storage` adapter.
/// * It keeps the five read outcomes distinct on the way into the
///   port's vocabulary: present → the document; absent →
///   `NOT_FOUND`; invalid → `STORAGE_ERROR`; forbidden → `FORBIDDEN`;
///   failure → `STORAGE_ERROR` (`SPEC.md` amendment 11). A host method that
///   throws is mapped the same way its matching variant would be:
///   a failed READ is never an uncertain WRITE and vice versa — an
///   exception around [read] becomes `STORAGE_ERROR`, an
///   exception around a WRITE becomes `uncertain`, because after the
///   host was called the landing can no longer be excluded
///   (amendment 8: re-read, never repeat).
library;

import 'package:aiset_core/aiset_core.dart';

import 'host_storage.dart';

/// The bridge adapter: implements the storage [AisetStorage] port by
/// calling [AisetHostStorage].
///
/// The app constructs this (or the bootstrap of the
/// same name does, given `host_api` parameters) and hands it to the
/// pipeline as the document's storage. One bridge is
/// one document — the amendment's host contract reads and saves
/// "the document" and names no addressing, so a host with several
/// documents provides one host object (or one bridge over its own
/// per-document adapter) per document.
final class AisetHostBridgeStorage implements AisetStorage {
  /// Bridges the host's [host] object.
  AisetHostBridgeStorage(this.host);

  /// The host's contract implementation. The bridge never holds
  /// anything else.
  final AisetHostStorage host;

  /// The host's declared guarantees, copied verbatim except for
  /// [AisetStorageCapabilities.mode], which is `host_api` by definition
  /// (the amendment fixes the mode; the host's note and every
  /// concurrency/persistence flag are the host's own words and
  /// are never replaced or defaulted).
  ///
  /// A host that sets an empty [AisetStorageCapabilities.note] gets the
  /// bridge's own note naming the mode, so a limitation shown by
  /// the UI always has some text; this adds no promise
  /// and removes none.
  @override
  AisetStorageCapabilities get capabilities {
    final declared = host.capabilities;
    return AisetStorageCapabilities(
      mode: StorageMode.hostApi,
      persistent: declared.persistent,
      conditionalWrite: declared.conditionalWrite,
      crossContextConcurrency: declared.crossContextConcurrency,
      sourcePreservation: declared.sourcePreservation,
      backup: declared.backup,
      history: declared.history,
      loadLkg: declared.loadLkg,
      changeNotifications: declared.changeNotifications,
      validationAuthority: declared.validationAuthority,
      note: declared.note.isEmpty
          ? 'host_api: the host declares the guarantees of its own '
              'place; concurrency and durability are the host\'s'
          : declared.note,
    );
  }

  /// One host [read] translated to the port's answer.
  ///
  /// The host's present answer becomes [AisetStoredDocument] with the
  /// host's token as [AisetStoredDocument.revision] and
  /// `loadedFrom: 'host'`. Every non-present outcome is a thrown
  /// [AisetFailure] in the port's established vocabulary (the same
  /// codes the built-in adapters use — the pipeline and the
  /// bootstrap already distinguish them):
  ///
  /// * absent → `NOT_FOUND` ("the document is not stored yet"),
  /// * invalid → `STORAGE_ERROR` ("an invalid document is not an absent
  ///   one"), never a seed license,
  /// * forbidden → `FORBIDDEN`,
  /// * failure / an unreachable host method → `STORAGE_ERROR`.
  @override
  Future<AisetStoredDocument> read() async {
    final AisetHostReadResult result;
    try {
      result = await host.read();
    } on AisetFailure catch (failure) {
      // A host that throws the structured failure directly:
      // its code is its answer, kept unless it is not a
      // read-outcome code at all.
      throw _readFailureFromHostThrow(failure);
    } on Object {
      throw AisetFailure(
        AisetErrorCode.storageError,
        'The host could not read its document; a failed read is a storage '
            'error and never an absent document (SPEC.md amendment 11, STO-05)',
      );
    }
    switch (result) {
      case AisetHostReadPresent(:final text, :final revision, :final metadata):
        if (revision.isEmpty) {
          // The token is the CAS precondition. A present document
          // without one cannot be written conditionally by
          // anyone, and hashing the text here would invent a revision the
          // host does not know (class doc).
          throw AisetFailure(
            AisetErrorCode.storageError,
            'The host returned a present document without a revision token; '
                'the bridge never invents one',
          );
        }
        return AisetStoredDocument(
          sourceText: text,
          revision: revision,
          loadedFrom: 'host',
          metadata: metadata,
        );
      case AisetHostReadAbsent():
        throw AisetFailure(
          AisetErrorCode.notFound,
          'The host confirms that no document is stored yet',
        );
      case AisetHostReadInvalid(:final reason):
        throw AisetFailure(
          AisetErrorCode.storageError,
          'The stored document is invalid at the host; an invalid document '
              'is not an absent one (SPEC.md amendment 11)',
          // The host NAMED this answer as
          // stored-but-uninterpretable, so the bridge says so in the
          // token the bootstrap classifies on
          // (`kAisetBootstrapInvalidOnSourceMarker`): without it
          // a corrupt host document would classify as UNAVAILABLE,
          // the one class with no LKG policy at all, and the
          // host's declared `loadLkg` seam would never be
          // consulted. An unavailable read answers without the
          // token, so the two stay apart.
          detail: reason.isEmpty
              ? kAisetBootstrapInvalidOnSourceMarker
              : '$kAisetBootstrapInvalidOnSourceMarker: $reason',
        );
      case AisetHostReadForbidden(:final reason):
        throw AisetFailure(
          AisetErrorCode.forbidden,
          'The host refuses access to this document',
          detail: reason,
        );
      case AisetHostReadFailure(:final reason):
        throw AisetFailure(
          AisetErrorCode.storageError,
          'The host storage failed to read the document; an unavailable '
              'store is never an absent document (STO-05)',
          detail: reason,
        );
    }
  }

  /// One host conditional write translated to the port's outcome.
  ///
  /// The four host answers map one-to-one to
  /// [AisetCommitStatus.committed], [AisetCommitStatus.revisionConflict],
  /// [AisetCommitStatus.rejected] and [AisetCommitStatus.uncertain], with the
  /// host's token and reason carried through. The
  /// bridge adds no [CommitReport] — that is the pipeline's own record —
  /// and calls the host exactly once: a timeout is `uncertain`,
  /// never a retry (amendment 8). An exception escaping the host
  /// method is likewise `uncertain` — after the call started,
  /// a lost write and a lost ACK are indistinguishable.
  ///
  /// A blank [expectedRevision] is refused locally (`rejected`)
  /// without calling the host, the same port precondition
  /// the native-file and Web adapters state (DECISION(port-contract)).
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
    try {
      final outcome =
          await host.compareAndSwap(expectedRevision: expectedRevision, sourceText: sourceText);
      switch (outcome) {
        case AisetHostCommitCommitted(:final revision):
          return AisetCommitResult(AisetCommitStatus.committed, revision: revision);
        case AisetHostCommitConflict(:final currentRevision):
          return AisetCommitResult(
            AisetCommitStatus.revisionConflict,
            revision: currentRevision,
            detail: currentRevision == null
                ? 'the host reports a conflict without disclosing the current revision'
                : 'the host holds $currentRevision',
          );
        case AisetHostCommitRejected(:final reason):
          return AisetCommitResult(AisetCommitStatus.rejected, detail: reason);
        case AisetHostCommitUncertain(:final reason):
          return AisetCommitResult(
            AisetCommitStatus.uncertain,
            detail: 'the host cannot establish the write${reason.isEmpty ? '' : ' ($reason)'}; '
                're-read the state, do not repeat the write',
          );
      }
    } on Object {
      return const AisetCommitResult(
        AisetCommitStatus.uncertain,
        detail: 'the host write threw after it was called; the landing '
            'cannot be excluded (SPEC.md amendment 8): re-read, never repeat',
      );
    }
  }

  /// One host initial create translated to the port's outcome.
  ///
  /// The host confirms; the bridge obeys:
  ///
  /// * committed → [AisetCommitStatus.committed] with the host's token;
  /// * already exists → [AisetCommitStatus.alreadyExists] with the host's
  ///   current token — convergence, not failure (port contract);
  /// * rejected → [AisetCommitStatus.rejected];
  /// * unsupported → [AisetCommitStatus.rejected] naming the stable
  ///   `UNSUPPORTED_CAPABILITY` code in the detail: a host without an
  ///   atomic create gets the honest refusal the port demands,
  ///   never an emulated read-then-write;
  /// * uncertain → [AisetCommitStatus.uncertain] with the re-read
  ///   instruction — the port admits that outcome for a create
  ///   precisely for this case, and a caller that treats it as
  ///   "nothing was written" would repeat the create blindly;
  /// * an exception around the host call → [AisetCommitStatus.uncertain],
  ///   because the create may have landed before the host
  ///   lost the connection.
  @override
  Future<AisetCommitResult> createIfAbsent(String sourceText) async {
    try {
      final outcome = await host.createIfAbsent(sourceText);
      switch (outcome) {
        case AisetHostCreateCommitted(:final revision):
          return AisetCommitResult(AisetCommitStatus.committed, revision: revision);
        case AisetHostCreateAlreadyExists(:final currentRevision):
          return AisetCommitResult(
            AisetCommitStatus.alreadyExists,
            revision: currentRevision,
            detail: 'the host already stores a document; the create wrote nothing',
          );
        case AisetHostCreateRejected(:final reason):
          return AisetCommitResult(
            AisetCommitStatus.rejected,
            detail: reason.isEmpty ? 'the host refused the initial create' : reason,
          );
        case AisetHostCreateUnsupported(:final reason):
          return AisetCommitResult(
            AisetCommitStatus.rejected,
            detail: 'UNSUPPORTED_CAPABILITY: $reason',
          );
        case AisetHostCreateUncertain(:final reason):
          // The host said "I cannot tell whether the create
          // landed". `rejected` in the port's vocabulary
          // ASSERTS "nothing was written", which is the one
          // thing nobody knows here — and a caller that
          // believed it would repeat the create blindly, exactly
          // the amendment-8 defect. So the answer is the
          // indeterminate class, as this method's own contract and
          // `AisetHostCreateUncertain` state.
          return AisetCommitResult(
            AisetCommitStatus.uncertain,
            detail: 'the host cannot establish whether the create landed'
                '${reason.isEmpty ? '' : ' ($reason)'}; re-read the state, '
                'never repeat the create',
          );
      }
    } on Object {
      return const AisetCommitResult(
        AisetCommitStatus.uncertain,
        detail: 'the host create threw after it was called; the landing '
            'cannot be excluded: re-read, never repeat the create',
      );
    }
  }

  /// Keeps a host-thrown [AisetFailure] on the read path in the
  /// read vocabulary: `NOT_FOUND`, `FORBIDDEN`, `SECRET_ACCESS_DENIED`
  /// and the storage codes are honest read answers;
  /// anything else (a host throwing, say, `REVISION_CONFLICT` from a
  /// read) is a host contract violation surfaced as `STORAGE_ERROR`
  /// rather than a code the pipeline would misread.
  static AisetFailure _readFailureFromHostThrow(AisetFailure failure) {
    const readCodes = {
      AisetErrorCode.notFound,
      AisetErrorCode.forbidden,
      AisetErrorCode.secretAccessDenied,
      AisetErrorCode.storageError,
      AisetErrorCode.payloadTooLarge,
      AisetErrorCode.lockTimeout,
      AisetErrorCode.unauthorized,
    };
    if (readCodes.contains(failure.code)) return failure;
    return AisetFailure(
      AisetErrorCode.storageError,
      'The host read failed outside the read contract '
          '(${failure.code}); surfaced as a storage error, never as absence',
      detail: failure.detail,
    );
  }

  @override
  String toString() => 'AisetHostBridgeStorage(${host.runtimeType})';
}
