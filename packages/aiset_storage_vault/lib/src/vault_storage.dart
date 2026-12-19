/// The encrypting `AisetStorage` decorator: `aiset_vault_v1` on the
/// text port, over any inner adapter.
///
/// This is the second half of `spec_aiset_extensions.md`
/// A-F2: the codec of [AisetVaultCodec] turns source text into armored
/// envelope text, and this class puts it *in front of a store* so that
/// the store — a file, a browser, a remote document API — only ever holds
/// the envelope, while the settings engine above only ever sees the
/// plaintext the host edits.
///
/// The five contracts this layer owns are the ones listed in
/// `proposal_aiset_p6_vault.md` ("P6b contract decisions"): revision
/// opacity, the `loadedFrom` token, the quota, absence versus
/// non-decryptability, and the capability declaration. Each is stated at
/// its implementation point below and pinned by name in
/// `test/vault_storage_contract_test.dart`.
library;

import 'dart:convert' show utf8;

import 'package:aiset_core/aiset_core.dart'
    show
        AisetCommitResult,
        AisetCommitStatus,
        AisetErrorCode,
        AisetFailure,
        AisetStorage,
        AisetStorageCapabilities,
        AisetStoredDocument,
        Limits,
        ValidationAuthority;

import 'vault_codec.dart'
    show
        AisetVaultCodec,
        AisetVaultFailure,
        AisetVaultFailureKind,
        AisetVaultKeyRequest,
        aisetVaultFormatId;

/// The `aiset_vault_v1` storage decorator: an [AisetStorage] that
/// stores nothing but envelope text.
///
/// ```text
/// engine / bootstrap            this class                 inner adapter
///   read()  →  plaintext  ←  decode(envelope)   ←   read()  →  envelope text
///   write(text)  →  encode(text)  →  compareAndSwap(envelope)
/// ```
///
/// ## What it holds, and what it never holds
///
/// Four immutable collaborators: the inner [AisetStorage], the
/// [AisetVaultCodec] that does the actual cryptography, the host's [key]
/// callback and the [limits] profile whose `maxFileSize` governs the
/// slot. There is no field for a key, a derived key, a passphrase or a
/// plaintext, and nothing is cached or persisted. That is
/// A-F2's rule that the key "is supplied by the host through an interface
/// and never reaches the server", stated as a structural property of
/// this class rather than as a promise about behaviour.
///
/// The wipe claim is the codec's, and deliberately no stronger: this layer
/// allocates no key buffer of its own, so the only honest statement is
/// that the buffers the codec layer allocated are zeroed before it
/// returns (see the wipe contract on [AisetVaultCodec]). Nothing
/// here "securely erases the key", and no Dart code can: under a
/// garbage-collected runtime a copy may already exist, and under dart2js
/// a list may be backed by a JS structure no code can
/// walk. What IS this layer's own, and observable in the
/// suite: the decorator adds no caching of its own, so every
/// read and every write reaches the host's callback again, and revoking
/// the key fails the NEXT operation rather than the one after some
/// remembered copy wore off.
///
/// ## Quota: the envelope governs (closes the open half of BT-04)
///
/// [Limits.maxFileSize] is enforced over the ENVELOPE bytes — the stored
/// representation, which is what every built-in adapter measures — so the
/// usable plaintext budget is strictly smaller than the declared
/// quota: base64 expands by 4/3 and the framing is real bytes, and
/// [AisetVaultCodec.envelopeTextBytesFor] gives the exact figure. A host
/// that edits through an 8 MiB vault quota gets a
/// capacity refusal at about 6 MiB of plaintext, which is documented
/// behavior here rather than a surprise from a backend.
///
/// One gate, not two. [AisetVaultCodec]'s own `maxEnvelopeTextBytes`
/// defaults to the same 8 MiB, and this layer checks its quota BEFORE the
/// codec is asked to encode, so with the shipped defaults the caller sees
/// THIS decorator's [AisetCommitStatus.rejected] and the envelope is
/// never even built. A host that configures a TIGHTER codec budget
/// gets the codec's typed `PAYLOAD_TOO_LARGE` refusal instead — a
/// size-only refusal either way, at the boundary the host itself
/// configured.
///
/// ## What is verified against what
///
/// As for the codec, the claim here is conformance to the DOCUMENTED
/// ENVELOPE SHAPE on the `AisetStorage` port. It is NOT byte-parity with
/// the Python reference engine: that engine implements neither
/// `aiset_vault_v1` nor the `document_api` envelope, so the compatibility
/// corpus cannot observe this class at all.
final class AisetVaultStorage implements AisetStorage {
  /// Wraps [inner] so that only [AisetVaultCodec]-shaped envelope text
  /// reaches it.
  ///
  /// * [inner] is the store the envelope lives in. Any port adapter is a
  ///   legal inner — memory, a native file, a browser store, a remote
  ///   profile — and this decorator adds no requirement of its own.
  /// * [codec] is the envelope codec. A production host should narrow its
  ///   allow-list to the cost it actually ships; a host whose suite
  ///   needs a cheap derive passes a small cost triple.
  /// * [key] is the host's key callback, handed to the codec and invoked
  ///   once per operation. It is never invoked speculatively: a read of an
  ///   absent document asks the store first and so never wakes the
  ///   keychain.
  /// * [limits] carries [Limits.maxFileSize], the quota the stored
  ///   envelope is measured against (see the quota section above).
  ///
  /// A non-positive [Limits.maxFileSize] is refused at construction, at
  /// runtime rather than by an `assert`: a vault whose quota is zero or
  /// negative refuses every document it is handed, which is a
  /// configuration bug and is cheapest to report where it was made. The
  /// refusal names the offending number and no content.
  AisetVaultStorage({
    required this.inner,
    required this.codec,
    required this.key,
    this.limits = Limits.defaultProfile,
  }) {
    if (limits.maxFileSize <= 0) {
      throw ArgumentError.value(
        limits.maxFileSize,
        'limits.maxFileSize',
        'a vault quota must be positive; zero or less refuses every document '
            'this decorator would store',
      );
    }
  }

  /// The store the envelope text is handed to.
  ///
  /// Public on purpose, and not only for symmetry: this decorator
  /// withholds `loadLkg`, so a host's route to its own backup chain, its
  /// editing-session boundary and its byte port is THIS object. A
  /// decorator that hid its inner store would turn an honest `false`
  /// capability into a capability the host cannot reach at all.
  final AisetStorage inner;

  /// The envelope codec that produces and interprets that text.
  final AisetVaultCodec codec;

  /// The host's key callback. The only form in which key material is
  /// reachable from this class at all, and it is reachable only by
  /// invoking it, never by reading it.
  final AisetVaultKeyRequest key;

  /// The resource-limit profile whose [Limits.maxFileSize] governs
  /// this vault slot.
  final Limits limits;

  /// The stable prefix of [AisetStoredDocument.loadedFrom] for every read
  /// that passed through this decorator.
  ///
  /// `DECISION(loaded-from-precise-token)` (`storage.dart:184-192`) makes
  /// `loadedFrom` the adapter's precise per-load token, copied
  /// verbatim onto the snapshot — and a decorator changes the
  /// representation that was actually read, so answering the inner
  /// `file` or `remote` while handing back decrypted plaintext would claim
  /// a provenance that is no longer true. The token is therefore composed
  /// from the inner one: `vault_file`, `vault_memory`,
  /// `vault_remote`. That keeps both properties the DECISION asks
  /// for — STABLE for a given backend, because the inner token is, and
  /// PRECISE, naming both layers the bytes came through.
  static const String loadedFromPrefix = 'vault_';

  /// The metadata key this decorator adds to every read result, valued
  /// with [aisetVaultFormatId] — a format constant, never content,
  /// so the tag a host can rely on is also a tag that cannot leak
  /// (`SEC-01`).
  static const String metadataKey = 'vault';

  /// The declared guarantees of this adapter.
  ///
  /// Re-read from the inner adapter on every access
  /// rather than snapshotted at construction:
  /// [AisetStorageCapabilities] is the adapter's single declared source
  /// of truth and an inner store may legitimately describe itself
  /// differently over its lifetime (the remote profiles'
  /// `advertisedCapabilities` seam is exactly that).
  ///
  /// Which flags are inherited and which are this decorator's own claim is
  /// the capability-honesty contract: a shipped editor disables a command
  /// when a flag is false, so a wrong flag either kills a working feature
  /// or produces an enabled-and-dead control.
  @override
  AisetStorageCapabilities get capabilities {
    final source = inner.capabilities;
    return AisetStorageCapabilities(
      // -- genuinely inherited: the vault changes the CONTENT of
      // the stored text, never the guarantees of the store behind it --
      mode: source.mode,
      persistent: source.persistent,
      conditionalWrite: source.conditionalWrite,
      crossContextConcurrency: source.crossContextConcurrency,
      // `backup` and `history` describe the inner store's slot rotation,
      // and that rotation still happens: under this decorator the bytes
      // being rotated are envelopes, so a chain of N backups is a chain of
      // N envelopes. Forwarding them is therefore truthful about what a
      // host can physically find in its own storage. What it can DO with
      // those bytes without the key is a different question,
      // answered by `loadLkg` below rather than by pretending the chain
      // is gone.
      backup: source.backup,
      history: source.history,
      // A notification from the inner store is still a notification about
      // this document: the envelope landed there through this same
      // adapter, so forwarding the flag makes no promise this layer would
      // have to keep.
      changeNotifications: source.changeNotifications,
      // -- this decorator's own claims ------------------------------------
      // The flag means "stores the original source text rather
      // than a decoded-and-re-encoded map" (`storage.dart:79-80`). A
      // vault slot holds opaque armored text that no layer here parses or
      // rebuilds, and the plaintext round-trips byte-exactly through
      // encode/decode, so the property the flag guards stays true.
      // Asserted with its reason, not copied.
      sourcePreservation: true,
      // A-F2 declares it: nothing behind this port validates
      // the document against a descriptor. An envelope is meaningless to a
      // backend, and the shape check this layer performs is the host's
      // thin validator (`spec_aiset_extensions.md` D3), not
      // extra authority inside the settings engine. Declared explicitly
      // rather than inherited-by-accident: an inner store that claimed
      // `descriptor` authority would be claiming it about bytes it cannot
      // read.
      validationAuthority: ValidationAuthority.none,
      // This class implements no byte port, so the honest declaration is
      // false whatever the inner adapter offers — and that is a behavior,
      // not only a label: the pipeline's opaque gate refuses an opaque
      // registration over a vault document instead of routing it through
      // the text port, which is what A-P6 requires. An encrypted vault
      // slot is a text-port document; an opaque blob is an inert
      // host-owned byte body. The argument is explicit rather than
      // defaulted, because `false` here is a DECLARATION this class
      // owes and not the absence of one.
      // ignore: avoid_redundant_argument_values
      supportsOpaque: false,
      // -- deliberately withheld ------------------------------------------
      // This adapter does NOT offer last-known-good recovery, so it says
      // false even where the inner adapter says true. Auto-restoring an
      // older ENCRYPTED revision is a design question with real security
      // consequences — a peer that can rewrite stored text could roll a
      // document back to a version it chose — and the
      // pipeline reads this flag as its gate, so a truthful false is the
      // only honest option today. The inner chain itself is
      // untouched and stays reachable by a host through [inner].
      loadLkg: false,
      note: _capabilitiesNote(source),
    );
  }

  /// Reads the stored envelope and hands back its plaintext.
  ///
  /// Outcomes, and the contract behind each:
  ///
  /// * **absent** — whatever the inner adapter throws propagates
  ///   UNCHANGED, `NOT_FOUND` included. Absence is never turned into an
  ///   empty plaintext, and this decorator asks the store before it ever
  ///   asks the host for a key.
  /// * **present and readable** — an [AisetStoredDocument] whose
  ///   [AisetStoredDocument.sourceText] is the plaintext, whose
  ///   [AisetStoredDocument.revision] is the INNER token verbatim, whose
  ///   [AisetStoredDocument.loadedFrom] is the composed vault token,
  ///   and whose metadata pairs the inner tags with [metadataKey].
  /// * **present but not decryptable** — the codec's [AisetVaultFailure]
  ///   propagates unchanged: [AisetVaultFailureKind.integrity] for a wrong
  ///   key or any change to the authenticated bytes,
  ///   [AisetVaultFailureKind.envelopeShape] for text that is not a valid
  ///   allowed envelope, [AisetVaultFailureKind.keyUnavailable] when the
  ///   host could not supply a key or its callback threw. None of those is
  ///   `NOT_FOUND`, so a stored document that will not open can never
  ///   masquerade as no document — and nothing is written on the way
  ///   out of a failed read.
  ///
  /// The third bullet covers a document this decorator never
  /// wrote as well: an already-stored PLAINTEXT document —
  /// the state a host reaches by pointing a vault at a store it used
  /// unencrypted — is refused as an
  /// [AisetVaultFailureKind.envelopeShape] failure, neither read
  /// as plaintext nor answered as absent. That is a deliberate choice
  /// over a permissive pass-plaintext-through reading, because a
  /// passthrough would let a peer who can rewrite stored text turn ANY
  /// vault document into an unauthenticated plaintext read, and would
  /// make a rotated key look like a working document. The cost is
  /// stated plainly rather than hidden: adopting a vault over an existing
  /// store is an explicit migration, not an automatic one.
  /// * **present but over quota** — an [AisetFailure] with
  ///   [AisetErrorCode.payloadTooLarge], the code the native-file
  ///   adapter's read already answers for the same condition, measured
  ///   over the stored envelope.
  ///
  /// A document that exists and decrypts to text its descriptor
  /// rejects stays exactly what it is: the pipeline's invalid-on-disk
  /// class, because this layer reports the plaintext and the engine
  /// validates it as it would any other document.
  @override
  Future<AisetStoredDocument> read() async {
    final stored = await inner.read();
    // The quota is the envelope's, and it is checked over what the
    // store actually handed back: an inner adapter that enforces nothing
    // must not be able to smuggle an oversized blob past a vault that
    // advertises a limit. This is the read-side mirror
    // of the write gate, not a second opinion on the same
    // bytes — an in-limit document cannot be refused by it.
    _requireWithinQuota(stored.sourceText);
    final plaintext = await codec.decode(stored.sourceText, key: key);
    return AisetStoredDocument(
      sourceText: plaintext,
      // CONTRACT 1, read direction: the inner token, VERBATIM. Nothing here
      // hashes, re-derives or re-encodes it. The built-in adapters do not
      // share one derivation rule — memory hashes the text, the native file
      // hashes the raw bytes, the remote document_api profile hashes bytes
      // on read and takes the server's ETag on write — so any local
      // recomputation here would create a second token space that
      // desynchronises from the CAS the inner adapter executes.
      revision: stored.revision,
      // CONTRACT 2: passed EXPLICITLY. `AisetStoredDocument.loadedFrom`
      // defaults to `'file'` (`storage.dart:169-176`) and the native-file
      // adapter relies on that default, so omitting this argument would not
      // fail to compile — it would silently report `file` for a document
      // read through memory, a browser store or a server.
      loadedFrom: '$loadedFromPrefix${stored.loadedFrom}',
      // CONTRACT 2's companion decision, made explicitly rather than by
      // accident: the inner provenance tags are FORWARDED, because they
      // describe the store the host owns and dropping them would be a
      // silent loss of host-visible information, and this decorator adds
      // one marker of its own so a host can see the document came
      // through the codec.
      metadata: {...stored.metadata, metadataKey: aisetVaultFormatId},
    );
  }

  /// Encrypts [sourceText] and conditionally writes the envelope.
  ///
  /// [expectedRevision] is handed to the inner adapter unchanged: it is
  /// the inner token a previous [read] or commit reported, which is
  /// the only token the inner CAS can meaningfully compare
  /// against.
  ///
  /// The inner [AisetCommitResult] is returned as the SAME object
  /// the inner adapter produced — status, revision, report and detail
  /// included. Every outcome is forwarded: `committed`,
  /// `revisionConflict` with the inner's current revision,
  /// `rejected`, and `uncertain`. This layer maps no status onto another
  /// and reports success nowhere the inner call did not commit,
  /// because the port's rule for an uncertain landing is "re-read the
  /// state, never repeat the write" and a decorator that tidied that
  /// answer up is exactly where a document would get written twice.
  ///
  /// A refusal to ENCODE — no key, a host callback that threw, an empty
  /// plaintext — propagates as the codec's typed failure and the inner
  /// adapter is never called, so nothing is stored and the previous
  /// version stands. An over-quota candidate is the one outcome reported
  /// as an [AisetCommitResult] rather than a throw, matching what the
  /// built-in adapters do for an oversized candidate.
  @override
  Future<AisetCommitResult> compareAndSwap({
    required String expectedRevision,
    required String sourceText,
  }) async {
    final envelope = await _envelopeFor(sourceText);
    if (envelope == null) {
      return _overQuotaRefusal(sourceText);
    }
    return inner.compareAndSwap(expectedRevision: expectedRevision, sourceText: envelope);
  }

  /// Encrypts [sourceText] and creates the document only while it is absent.
  ///
  /// The create goes through the inner adapter's own create-if-absent, so
  /// the port's convergence rule survives the decorator: a racing second
  /// launch gets [AisetCommitStatus.alreadyExists] with the revision of
  /// the EXISTING envelope, forwarded exactly, and neither launcher
  /// clobbers the other.
  ///
  /// The port's rule that a document which exists but cannot be read is
  /// `STORAGE_ERROR` rather than absence is the inner adapter's to enforce
  /// and this layer does not weaken it: the inner call's throw propagates
  /// unchanged, and an envelope this decorator cannot interpret is never
  /// reported as "absent, so seed it".
  @override
  Future<AisetCommitResult> createIfAbsent(String sourceText) async {
    final envelope = await _envelopeFor(sourceText);
    if (envelope == null) {
      return _overQuotaRefusal(sourceText);
    }
    return inner.createIfAbsent(envelope);
  }

  @override
  String toString() => 'AisetVaultStorage($loadedFromPrefix${inner.runtimeType})';

  // -- internals ------------------------------------------------------------

  /// The envelope text to store for [plaintext], or `null` when the result
  /// would not fit [Limits.maxFileSize].
  ///
  /// The size question is answered BEFORE the codec is asked to encode,
  /// from [AisetVaultCodec.envelopeTextBytesFor], which is exact by
  /// construction rather than an estimate: the framing is fixed-width text
  /// and only the payload's base64 moves with the plaintext length.
  /// Answering it up front is what keeps a too-large document from drawing
  /// randomness, consulting the host's keychain and running a full scrypt
  /// derive on its way to a refusal.
  Future<String?> _envelopeFor(String plaintext) async {
    if (!_fitsQuota(plaintext)) {
      return null;
    }
    return codec.encode(plaintext, key: key);
  }

  /// Whether the envelope of a plaintext of this size fits the vault quota.
  bool _fitsQuota(String plaintext) =>
      codec.envelopeTextBytesFor(utf8.encode(plaintext).length) <= limits.maxFileSize;

  /// The refusal of an over-quota write: [AisetCommitStatus.rejected], a
  /// detail that names SIZES ONLY, and no inner call.
  ///
  /// `SEC-01` binds the detail: it may say how many bytes were asked for
  /// and how many are allowed, and it may never quote the document.
  AisetCommitResult _overQuotaRefusal(String plaintext) {
    final wouldBe = codec.envelopeTextBytesFor(utf8.encode(plaintext).length);
    return AisetCommitResult(
      AisetCommitStatus.rejected,
      detail: 'the encrypted envelope would be $wouldBe bytes, '
          'the vault limit is ${limits.maxFileSize}',
    );
  }

  /// The read-path quota refusal, in the code the text port already uses
  /// for an over-large stored document.
  void _requireWithinQuota(String storedText) {
    final size = utf8.encode(storedText).length;
    if (size <= limits.maxFileSize) {
      return;
    }
    throw AisetFailure(
      AisetErrorCode.payloadTooLarge,
      'The stored envelope exceeds the ${limits.maxFileSize}-byte vault limit',
      // Sizes only, never a slice of the stored text: for a vault the
      // stored text is an envelope, and its payload is exactly the bytes
      // that must not reach a log line.
      detail: '$size bytes',
    );
  }

  /// The capability note: what this layer guarantees, what the envelope
  /// means for the host's own storage, and what was withheld.
  ///
  /// The proposal's rule is that the note must say the document is
  /// encrypted at rest, so a host inspecting a file or a server body by
  /// hand is never surprised by an envelope. The inner
  /// note is carried along, because it holds the inner adapter's own
  /// limits — its durability sentence, its single-writer warning — and
  /// those stay true of the composed store.
  String _capabilitiesNote(AisetStorageCapabilities source) {
    final buffer = StringBuffer('$loadedFromPrefix$aisetVaultFormatId: ')
      ..write('the stored text is an encrypted envelope, so the bytes this ')
      ..write('adapter writes into its own store are never the document a host ')
      ..write('edits; the usable plaintext budget is smaller than the ')
      ..write('${limits.maxFileSize}-byte quota by the envelope overhead. ')
      ..write('Last-known-good recovery of encrypted documents is not offered ')
      ..write('(loadLkg is declared false even when the inner store keeps a ')
      ..write('chain): auto-restoring an older encrypted revision is an unmade ')
      ..write('security decision, not a capability this layer can promise. ');
    if (source.supportsOpaque) {
      buffer.write('The inner store offers a byte port; this decorator does not. ');
    }
    if (source.validationAuthority != ValidationAuthority.none) {
      buffer
        ..write('The inner store declares validation authority ')
        ..write('"${source.validationAuthority.label}" over its own bytes, not ')
        ..write('over the plaintext inside them. ');
    }
    if (source.note.isNotEmpty) {
      buffer.write('inner: ${source.note}');
    }
    return buffer.toString();
  }
}
