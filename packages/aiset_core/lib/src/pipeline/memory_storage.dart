part of 'pipeline.dart';

/// The ephemeral memory store: the storage mode the amendment keeps for
/// tests and temporary documents, never a fourth persistent user mode
/// (`SPEC.md` amendment 10).
///
/// It implements the same [AisetStorage] port as every real adapter, with
/// honest capabilities: [AisetStorageCapabilities.persistent] is false,
/// conditional write is true because the compare-and-swap is atomic inside the
/// isolate, and backup/history/LKG are false because this store keeps no
/// chain. A host therefore gets no last-known-good promise from it, exactly as
/// the amendment requires.
///
/// Two services may be registered against one instance of this store —
/// that is how a test proves the concurrency rule from the outside:
/// whichever writer holds the current revision wins, and the other is refused
/// with `REVISION_CONFLICT` while the stored bytes stay untouched.
final class AisetMemoryStorage implements AisetStorage {
  /// Creates a store holding [initialText]; pass [absent] to start with no
  /// document at all, the state an initial create must confirm into.
  AisetMemoryStorage({String initialText = '', bool absent = false})
      : _text = absent ? null : initialText,
        _revision = absent ? null : sourceRevisionOfText(initialText);

  String? _text;
  String? _revision;

  /// Whether nothing is stored yet.
  bool get isAbsent => _text == null;

  /// The stored text, or `null` when nothing is stored.
  String? get text => _text;

  /// The revision of the stored bytes, or `null`.
  String? get revision => _revision;

  @override
  AisetStorageCapabilities get capabilities =>
      const AisetStorageCapabilities(
        mode: StorageMode.memory,
        persistent: false,
        conditionalWrite: true,
        crossContextConcurrency: false,
        sourcePreservation: true,
        backup: false,
        history: false,
        loadLkg: false,
        changeNotifications: false,
        validationAuthority: ValidationAuthority.none,
        note: 'memory store: ephemeral, one isolate, no backup chain',
      );

  @override
  Future<AisetStoredDocument> read() async {
    final text = _text;
    final revision = _revision;
    if (text == null || revision == null) {
      throw AisetFailure(AisetErrorCode.notFound, 'The document is not stored yet');
    }
    return AisetStoredDocument(sourceText: text, revision: revision, loadedFrom: 'memory');
  }

  @override
  Future<AisetCommitResult> compareAndSwap({
    required String expectedRevision,
    required String sourceText,
  }) async {
    final current = _revision;
    if (current != null && current != expectedRevision) {
      return AisetCommitResult(AisetCommitStatus.revisionConflict, revision: current);
    }
    _text = sourceText;
    _revision = sourceRevisionOfText(sourceText);
    return AisetCommitResult(AisetCommitStatus.committed, revision: _revision);
  }

  /// Stores [sourceText] only while nothing is stored yet
  /// (`SPEC.md` amendment 11: the initial create is create-if-absent).
  ///
  /// The check and the write are one synchronous body with no
  /// await between them, so two concurrent callers inside this
  /// isolate cannot both see "absent": exactly one gets
  /// [AisetCommitStatus.committed] and the other
  /// [AisetCommitStatus.alreadyExists] with the winner's revision. Like the
  /// rest of this store the guarantee is in-isolate only, which
  /// [capabilities] already declares (`crossContextConcurrency:
  /// false`).
  ///
  /// The CAS behavior of this test double is deliberately
  /// left alone: a store whose [compareAndSwap] runs on an absent
  /// document still creates it, which no durable adapter may do.
  @override
  Future<AisetCommitResult> createIfAbsent(String sourceText) async {
    final existing = _revision;
    if (existing != null) {
      return AisetCommitResult(
        AisetCommitStatus.alreadyExists,
        revision: existing,
        detail: 'a document is already stored; a create never overwrites it',
      );
    }
    _text = sourceText;
    _revision = sourceRevisionOfText(sourceText);
    return AisetCommitResult(AisetCommitStatus.committed, revision: _revision);
  }

  @override
  String toString() => 'AisetMemoryStorage(${_revision ?? '<absent>'})';

  /// Replaces the stored bytes the way a writer outside this
  /// service would: without a revision check and without telling
  /// anyone.
  ///
  /// This exists so a test can prove the pipeline's
  /// claim about concurrent writes: an adapter that holds the
  /// current revision wins, and a writer whose revision went
  /// stale is refused while the foreign bytes stay untouched.
  void writeExternally(String sourceText) {
    _text = sourceText;
    _revision = sourceRevisionOfText(sourceText);
  }
}

/// The ephemeral memory store of opaque bytes
/// (`spec_aiset_extensions.md` A-P6), the test reference for the byte
/// port [AisetOpaqueStorage].
///
/// A SEPARATE class rather than a mode of [AisetMemoryStorage],
/// deliberately: the text store keeps a `String` and the byte store
/// keeps a `List<int>`, and one class carrying both would put a branch
/// on the path of every text case in the suite. So [AisetMemoryStorage]
/// is untouched and this class implements the byte port alone.
///
/// Its capabilities are the memory store's, with
/// [AisetStorageCapabilities.supportsOpaque] true: ephemeral,
/// in-isolate CAS, no backup chain, and
/// [ValidationAuthority.none] because nothing here is ever interpreted.
/// [Limits.maxFileSize] is enforced by this class itself on every
/// write: the core has no other reader of that limit, so an opaque
/// memory store that did not check it would enforce nothing.
/// Reads do NOT re-check the limit — and they do not need
/// to for any state this API can produce: every
/// blob that ENTERED through [compareAndSwapBytes] or
/// [createIfAbsentBytes] passed the write check on its way
/// in, so only a host-seeded [initialBytes] above the
/// limit could make [readBytes] hand back an
/// oversized blob — test-double territory, and the same
/// self-enforcing posture the interface documents.
///
/// Byte exactness is structural: no codec is on any path of this
/// class, so what is written is what [readBytes] hands back. The stored
/// blob and the returned one are each a copy, so neither the caller's
/// array nor the store can be changed under the other.
///
/// The [AisetStorage] text port is implemented ONLY because
/// [AisetDocumentRegistration.storage] takes that type — and every
/// one of its three members throws `UNSUPPORTED_CAPABILITY`. A byte store
/// has no text view to give, and answering a text read of an
/// opaque blob by decoding it would be exactly the parse
/// `spec_aiset_extensions.md` A-P6 forbids.
final class AisetMemoryOpaqueStorage implements AisetStorage, AisetOpaqueStorage {
  /// Creates a store holding [initialBytes]; pass [absent] to start with
  /// no document at all, the state a create must confirm into. [limits]
  /// carries the [Limits.maxFileSize] every write is checked against.
  AisetMemoryOpaqueStorage({
    List<int> initialBytes = const [],
    bool absent = false,
    this.limits = Limits.defaultProfile,
  })  : _bytes = absent ? null : List<int>.of(initialBytes),
        _revision = absent ? null : sourceRevisionOfBytes(initialBytes);

  /// The resource-limit profile of this store; only
  /// [Limits.maxFileSize] is consulted.
  final Limits limits;

  List<int>? _bytes;
  String? _revision;

  /// Whether nothing is stored yet.
  bool get isAbsent => _bytes == null;

  /// A copy of the stored bytes, or `null` when nothing is stored.
  List<int>? get bytes {
    final stored = _bytes;
    return stored == null ? null : List<int>.of(stored);
  }

  /// The revision of the stored bytes, or `null`.
  String? get revision => _revision;

  @override
  AisetStorageCapabilities get capabilities =>
      const AisetStorageCapabilities(
        mode: StorageMode.memory,
        persistent: false,
        conditionalWrite: true,
        crossContextConcurrency: false,
        sourcePreservation: true,
        backup: false,
        history: false,
        loadLkg: false,
        changeNotifications: false,
        validationAuthority: ValidationAuthority.none,
        supportsOpaque: true,
        note: 'memory store: ephemeral, one isolate, no backup chain; '
            'opaque bytes are never parsed',
      );

  @override
  Future<AisetOpaqueDocument> readBytes() async {
    final stored = _bytes;
    final revision = _revision;
    if (stored == null || revision == null) {
      throw AisetFailure(AisetErrorCode.notFound, 'The document is not stored yet');
    }
    return AisetOpaqueDocument(
      bytes: List<int>.of(stored),
      revision: revision,
      loadedFrom: 'memory',
    );
  }

  /// The text port of [AisetStorage], refused by
  /// contract: an opaque blob has no text view
  /// (`spec_aiset_extensions.md` A-P6).
  ///
  /// These three members exist only so this store can be carried by
  /// [AisetDocumentRegistration]'s `AisetStorage`-typed
  /// [storage] field. A host that reads
  /// an opaque document through the text port gets a loud
  /// `UNSUPPORTED_CAPABILITY` naming the method to use instead of
  /// a decode of bytes that may not be UTF-8 — never a
  /// silent fallback.
  @override
  Future<AisetStoredDocument> read() async {
    throw _noTextView('read');
  }

  @override
  Future<AisetCommitResult> compareAndSwap({
    required String expectedRevision,
    required String sourceText,
  }) async {
    throw _noTextView('compareAndSwap');
  }

  @override
  Future<AisetCommitResult> createIfAbsent(String sourceText) async {
    throw _noTextView('createIfAbsent');
  }

  /// The refusal of one text-port member named by [member].
  AisetFailure _noTextView(String member) => AisetFailure(
        AisetErrorCode.unsupportedCapability,
        'An opaque byte store has no text view; $member is not supported',
        detail: 'read and replace the blob through readBytes, '
            'compareAndSwapBytes and createIfAbsentBytes '
            '(spec_aiset_extensions.md A-P6)',
      );

  @override
  Future<AisetCommitResult> compareAndSwapBytes({
    required String expectedRevision,
    required List<int> bytes,
  }) async {
    final current = _revision;
    if (current != null && current != expectedRevision) {
      return AisetCommitResult(AisetCommitStatus.revisionConflict, revision: current);
    }
    final refusal = _limitRefusal(bytes);
    if (refusal != null) return refusal;
    _bytes = List<int>.of(bytes);
    _revision = sourceRevisionOfBytes(bytes);
    return AisetCommitResult(AisetCommitStatus.committed, revision: _revision);
  }

  /// Stores [bytes] as the initial blob only while nothing is stored yet
  /// (`SPEC.md` amendment 11, the byte form of
  /// [AisetMemoryStorage.createIfAbsent]).
  ///
  /// The check and the write are one synchronous body with no await
  /// between them, so two concurrent callers inside this isolate cannot
  /// both see "absent": exactly one gets [AisetCommitStatus.committed]
  /// and the other [AisetCommitStatus.alreadyExists] with the winner's
  /// revision. As in the text store the guarantee is in-isolate only,
  /// which [capabilities] declares, and this test double's CAS likewise
  /// creates on an absent document — a durable adapter must not, and the
  /// native-file one does not.
  @override
  Future<AisetCommitResult> createIfAbsentBytes(List<int> bytes) async {
    final existing = _revision;
    if (existing != null) {
      return AisetCommitResult(
        AisetCommitStatus.alreadyExists,
        revision: existing,
        detail: 'a document is already stored; a create never overwrites it',
      );
    }
    final refusal = _limitRefusal(bytes);
    if (refusal != null) return refusal;
    _bytes = List<int>.of(bytes);
    _revision = sourceRevisionOfBytes(bytes);
    return AisetCommitResult(AisetCommitStatus.committed, revision: _revision);
  }

  @override
  String toString() =>
      'AisetMemoryOpaqueStorage(${_revision ?? '<absent>'})';

  /// [AisetCommitStatus.rejected] with a value-free reason for a blob
  /// over the declared limit, and `null` when [bytes] fit. Nothing is
  /// stored on the refusal.
  AisetCommitResult? _limitRefusal(List<int> bytes) {
    if (bytes.length <= limits.maxFileSize) return null;
    return AisetCommitResult(
      AisetCommitStatus.rejected,
      detail: 'the blob exceeds the ${limits.maxFileSize}-byte limit',
    );
  }
}
