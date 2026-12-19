/// The `aiset_vault_v1` envelope codec: plaintext source text in,
/// armored envelope text out, and the way back.
part of 'vault_codec.dart';

/// The host's answer to a key challenge: the key bytes, or nothing.
///
/// * Returning `null` means "no key available". The codec reports
///   [AisetVaultFailureKind.keyUnavailable] and touches nothing: no
///   derive, no write, and no claim about the stored document.
/// * Throwing means the host's own retrieval failed. It is wrapped in
///   an [AisetVaultFailureKind.keyUnavailable] failure that names the
///   cause's TYPE and carries no key content.
/// * Returning bytes hands them to this layer for exactly one
///   derive. They are copied into a codec-owned buffer and BOTH the copy
///   and the derived key are zeroed after use (see the wipe contract on
///   [AisetVaultCodec]), so a host SHOULD pass a list it is free to
///   discard and SHOULD NOT pass a longer-lived buffer it
///   depends on reading again unchanged.
///
/// The bytes are the scrypt PASSPHRASE, i.e. the KDF
/// input — NOT an AES key. The codec derives the key with the
/// envelope's own cost parameters and salt, which is the whole point
/// of the KDF: raw user text, a low-entropy secret,
/// must not become an AES key directly.
typedef AisetVaultKeyRequest = FutureOr<List<int>?> Function(AisetVaultKeyChallenge challenge);

/// The reason the codec needs a key.
enum AisetVaultKeyPurpose {
  /// A new envelope is being written: the codec generated a fresh salt and
  /// needs a key to seal under.
  encode,

  /// An existing envelope is being opened.
  decode,
}

/// What the codec asks the host for when it needs a key.
///
/// The challenge carries ONLY envelope metadata — the cost
/// triple and the salt, both stored in the clear inside the
/// envelope — so a host can implement the callback without this package
/// holding anything secret, and can log the challenge safely.
final class AisetVaultKeyChallenge {
  /// Builds a challenge.
  const AisetVaultKeyChallenge({
    required this.kdf,
    required this.salt,
    required this.purpose,
  });

  /// The scrypt cost triple the envelope asks for (or the codec's own
  /// configured default, when encoding).
  ///
  /// It has ALREADY been checked against the
  /// [AisetVaultKdfAllowList], so a host may treat it as bounded work.
  final AisetVaultKdfParams kdf;

  /// The envelope's salt, exactly [aisetVaultSaltLength] bytes (for an
  /// encode: the freshly generated one).
  final Uint8List salt;

  /// Why the key is being asked for.
  final AisetVaultKeyPurpose purpose;

  @override
  String toString() => 'AisetVaultKeyChallenge(${purpose.name}, $kdf)';
}

/// Encrypts source text into an `aiset_vault_v1` envelope, and back.
///
/// ## The host owns the key
///
/// Key bytes arrive through an [AisetVaultKeyRequest] callback at the
/// moment they are needed. No field of this package holds a
/// key, a derived key, or a passphrase: nothing is cached, memoized
/// or persisted, before, during or after a call. That is
/// `spec_aiset_extensions.md` A-F2's rule that the key "is
/// supplied by the host through an interface and never reaches the
/// server", stated as a structural property of this
/// class rather than as a promise about behaviour.
///
/// ## Order of operations on decode
///
/// 1. budget, then the envelope SHAPE and the KDF
///    allow-list — no key is requested and nothing is derived;
/// 2. request the key from the host;
/// 3. derive the key with the envelope's cost triple and salt;
/// 4. verify the GCM tag against the canonical framing, and only then
///    produce plaintext.
///
/// Step 1 before step 3 is the point. RFC 7914 §14 says a system must
/// protect against "attackers presenting unreasonably large parameters",
/// and a storage codec's input is exactly bytes a hostile or broken peer
/// wrote. [AisetVaultCodec.derivator] is the seam that makes the ordering
/// observable: a test injects a counting derivator and asserts
/// ZERO calls for every rejected envelope, so "refused without
/// deriving" is pinned by a counter rather than argued from a timing.
///
/// ## Randomness, and the two limits that come with it
///
/// Each [encode] draws a fresh [aisetVaultSaltLength]-byte salt and a
/// fresh [aisetVaultNonceLength]-byte nonce from [random]; the default
/// [AisetVaultRandom.secure] is a CSPRNG. The seam exists so the suite
/// can be deterministic WITHOUT changing what production does.
///
/// The shipped shape inherits two hard bounds from AES-GCM. They are
/// properties of the format this codec writes, not of
/// this implementation, and a host should size its
/// document lifecycle around them:
///
/// * **Nonce reuse is catastrophic.** Under one derived key, a
///   repeated 96-bit nonce leaks the GHASH subkey — after which messages
///   can be forged — and reveals the XOR of the two plaintexts. Nothing
///   detects it: a codec that reused a nonce would still round-trip
///   perfectly. That is why non-reuse is pinned as its own property
///   here instead of being inferred from a round trip.
/// * **A random nonce is bounded per key.** NIST SP 800-38D §8.3 requires
///   the probability of a repeated (key, IV) pair over a key's lifetime
///   to be no greater than 2^-32; for a 96-bit random IV that bound
///   permits at most **2^32 encryptions under one derived key**.
///   This envelope uses a random 96-bit nonce, so it lives under
///   exactly that limit.
///
/// Both are why [encode] draws fresh randomness on every
/// call rather than deriving the salt or the nonce from the document, and
/// why a host must NOT build a "deterministic vault write" by pinning
/// [random]: that is precisely how a nonce repeat would be manufactured.
/// Rotating the host's key material resets the counter — a new
/// passphrase derives a different key, so a new 2^32 budget.
///
/// ## The wipe contract, stated exactly
///
/// This codec zeroes, in a `finally`, every buffer IT allocates for key
/// handling: the derived key and its own copy of the host's
/// bytes. It keeps no key material in a field, so nothing
/// outlives the call.
///
/// It does NOT claim to "securely erase the key", and cannot.
/// Under a garbage-collected runtime a copy of those bytes may already
/// exist — the collector may move and duplicate
/// objects — and under dart2js a list may be backed by a JS structure
/// this code cannot walk. pointycastle's own state (the scrypt ROMix
/// table, the AES key schedule, the intermediate
/// `Uint8List`s inside `ScryptParameters`/`KeyParameter`)
/// is not ours to erase and does not get erased. The honest claim is
/// the narrow one above: no retention by this layer, and the
/// buffers this layer allocated are zeroed before it returns.
///
/// ## Cost of the shipped default
///
/// `n = 32768, r = 8, p = 1` needs 32 MiB of scrypt work memory per
/// derive ([AisetVaultKdfParams.memoryBytes]) and measured ~321 ms on
/// the Dart VM against ~2 671 ms under Node on the host this was
/// developed on — one-host measurements, not a benchmark, and the
/// ~8× web factor is why unlocking a vault in a browser is a multi-second
/// operation. The derive is synchronous, so a Flutter host should keep it
/// off the UI isolate. [AisetVaultKdfParams.testDefault] is what this
/// package's own suite runs on; the shipped default is pinned by
/// exactly one test rather than by dozens of them.
///
/// ## What this codec does NOT do
///
/// It is a pure text transform. It does not implement `AisetStorage`,
/// does not compute a revision token, does not declare capabilities
/// and does not know what a document id is: the decorator over
/// the storage port wraps this class and owns those five
/// things, per the P6b contract decisions in
/// `proposal_aiset_p6_vault.md`. [envelopeTextBytesFor] and
/// [fitsBudget] exist so that decorator can answer "will this fit?"
/// before it writes.
final class AisetVaultCodec {
  /// Builds a codec.
  ///
  /// Every parameter is a policy the host owns, and every default is the
  /// reference's shipped shape:
  ///
  /// * [kdf] — the cost triple new envelopes are written with. Default
  ///   [AisetVaultKdfParams.referenceDefault] (`n=32768, r=8, p=1`).
  /// * [allowList] — the triples DECODE may derive. Default
  ///   [AisetVaultKdfAllowList.standard], i.e. the shipped triple plus
  ///   [AisetVaultKdfParams.testDefault] so a test-built codec needs no
  ///   extra wiring. A production host should pass
  ///   [AisetVaultKdfAllowList.referenceOnly].
  /// * [random] — the salt and nonce source. Default
  ///   [AisetVaultRandom.secure].
  /// * [derivator] — the scrypt implementation, and the test seam for the
  ///   call-count proof. Default [AisetVaultKeyDerivator.scrypt].
  /// * [cipher] — the AEAD, and the seam the AES-256-GCM known-answer test
  ///   drives so it exercises production code rather than a copy of it.
  ///   Default [AisetVaultCipher.aes256Gcm].
  /// * [maxEnvelopeTextBytes] — the size gate over the STORED
  ///   representation, in UTF-8 bytes. Default
  ///   [defaultMaxEnvelopeTextBytes]. It governs the
  ///   envelope only, never the plaintext, because the quota of a
  ///   vault is a quota over what is stored and an envelope is
  ///   strictly larger than its plaintext. Pass `null` to let
  ///   the storage adapter answer for size: a decorator that
  ///   already enforces the limit over the text it is about to hand
  ///   down must NOT also enforce it here, or one in-limit document is
  ///   refused twice for no stated reason.
  ///
  /// [kdf] outside [allowList] is refused at construction: a codec
  /// that would write an envelope it refuses to open is a configuration
  /// bug, and it is cheaper to refuse to exist than to discover
  /// that on the second load.
  AisetVaultCodec({
    this.kdf = AisetVaultKdfParams.referenceDefault,
    AisetVaultKdfAllowList? allowList,
    AisetVaultRandom? random,
    AisetVaultKeyDerivator? derivator,
    AisetVaultCipher? cipher,
    this.maxEnvelopeTextBytes = defaultMaxEnvelopeTextBytes,
  })  : allowList = allowList ?? AisetVaultKdfAllowList.standard,
        random = random ?? AisetVaultRandom.secure(),
        derivator = derivator ?? AisetVaultKeyDerivator.scrypt(),
        cipher = cipher ?? AisetVaultCipher.aes256Gcm() {
    if (!this.allowList.contains(kdf)) {
      throw ArgumentError.value(
        kdf,
        'kdf',
        'the encode cost must be inside the decode allow-list, or envelopes '
        'written by this codec could never be read back',
      );
    }
    if (maxEnvelopeTextBytes != null && maxEnvelopeTextBytes! <= 0) {
      throw ArgumentError.value(maxEnvelopeTextBytes, 'maxEnvelopeTextBytes', 'must be positive');
    }
  }

  /// The default size gate: the same 8 MiB as
  /// `Limits.defaultProfile.maxFileSize`, so a codec refusal and the
  /// built-in adapters' refusal land on one threshold instead of two
  /// competing ones.
  static const int defaultMaxEnvelopeTextBytes = 8 * 1024 * 1024;

  /// The cost triple new envelopes are written with.
  final AisetVaultKdfParams kdf;

  /// The triples decode is willing to derive.
  final AisetVaultKdfAllowList allowList;

  /// The salt and nonce source.
  final AisetVaultRandom random;

  /// The scrypt implementation the codec derives through.
  final AisetVaultKeyDerivator derivator;

  /// The authenticated cipher the codec seals and opens with.
  final AisetVaultCipher cipher;

  /// The largest envelope text this codec will produce or accept, in UTF-8
  /// bytes, or `null` for no gate.
  final int? maxEnvelopeTextBytes;

  /// Encrypts [plaintext] and returns the envelope text to store.
  ///
  /// The result is one line of strict JSON — a subset of the JSON5 the
  /// storage layer speaks. It is opaque text as far as the store is
  /// concerned: the store keeps it byte for byte, and the settings engine
  /// never sees it.
  ///
  /// Throws [AisetVaultFailure]:
  ///
  /// * [AisetVaultFailureKind.envelopeShape] for an over-budget envelope,
  ///   or for an empty [plaintext]: an empty document would store a
  ///   payload of nothing but a tag, which the shape check cannot tell
  ///   apart from a truncated envelope, and a storage port
  ///   that reports "no document" for an absent file has no way to
  ///   represent the difference;
  /// * [AisetVaultFailureKind.keyUnavailable] when [key] answers `null`.
  ///
  /// Two calls with the same [plaintext] and the same [key] return
  /// DIFFERENT text, because each draws a fresh salt and a fresh
  /// nonce. A revision token computed over the stored text therefore
  /// changes on every write even when the plaintext does not — which is
  /// what `AisetStoredDocument.revision` has to mean for a vault,
  /// and what makes "the vault never reuses a nonce" observable
  /// through the revision alone.
  Future<String> encode(String plaintext, {required AisetVaultKeyRequest key}) async {
    final plaintextBytes = utf8.encode(plaintext);
    if (plaintextBytes.isEmpty) {
      throw _shape('An empty document is not a vaultable plaintext.', detail: 'plaintext is empty');
    }
    // The size gate is evaluated BEFORE a key is asked for, and it
    // measures the ENVELOPE, not the plaintext: the envelope's width is
    // exactly computable in advance ([envelopeTextBytesFor]), so an
    // over-budget document is refused without drawing randomness, without
    // consulting the host and without deriving anything.
    if (!fitsBudget(plaintextBytes.length)) {
      throw AisetVaultFailure(
        AisetVaultFailureKind.envelopeShape,
        AisetErrorCode.payloadTooLarge,
        'The encrypted envelope of this document would exceed the size this '
        'vault accepts, so nothing was written.',
        detail: 'envelope text would be ${envelopeTextBytesFor(plaintextBytes.length)} '
            'bytes, limit is $maxEnvelopeTextBytes',
      );
    }
    final salt = _draw(random.nextSalt, aisetVaultSaltLength, 'salt');
    final nonce = _draw(random.nextNonce, aisetVaultNonceLength, 'nonce');
    final hostKey = await _requestKey(
      key,
      AisetVaultKeyChallenge(kdf: kdf, salt: salt, purpose: AisetVaultKeyPurpose.encode),
    );
    try {
      final derived = derivator.derive(hostKey: hostKey, params: kdf, salt: salt);
      try {
        final payload = cipher.seal(
          key: derived,
          nonce: nonce,
          aad: _framingFor(kdf: kdf, salt: salt, nonce: nonce),
          plaintext: plaintextBytes,
        );
        return _renderEnvelope(kdf: kdf, salt: salt, nonce: nonce, payload: payload);
      } finally {
        wipeVaultBuffer(derived);
      }
    } finally {
      wipeVaultBuffer(hostKey);
    }
  }

  /// Opens [envelopeText] and returns the plaintext source text.
  ///
  /// Never returns garbage on a wrong key or a changed
  /// byte, and never returns anything at all unless the tag verified: an
  /// [AisetVaultFailureKind.integrity] refusal is the only outcome for an
  /// envelope that does not authenticate. An attacker who can rewrite
  /// stored text can therefore make a document unreadable, but
  /// cannot make it read as something else —
  /// which is the property A-F2's envelope exists to provide.
  ///
  /// Throws [AisetVaultFailure]:
  ///
  /// * [AisetVaultFailureKind.envelopeShape] when the text is not a valid,
  ///   allowed envelope — including a KDF cost outside the allow-list,
  ///   which is refused WITHOUT requesting a key and WITHOUT deriving;
  /// * [AisetVaultFailureKind.keyUnavailable] when [key] answers `null`;
  /// * [AisetVaultFailureKind.integrity] when the tag does not verify.
  ///
  /// A refusal never carries the plaintext, the ciphertext, the salt, the
  /// nonce, or a decoded field value.
  Future<String> decode(String envelopeText, {required AisetVaultKeyRequest key}) async {
    _checkBudget(envelopeText);
    // Step 1: the shape check, allow-list included. Everything
    // refusable without a key is refused here, first, and a throw from
    // inside leaves this method before the host is ever asked.
    final envelope = _parseEnvelope(envelopeText, allowList);

    // Step 2: only now is the host asked for a key.
    final hostKey = await _requestKey(
      key,
      AisetVaultKeyChallenge(
        kdf: envelope.kdf,
        salt: envelope.salt,
        purpose: AisetVaultKeyPurpose.decode,
      ),
    );
    try {
      // Step 3: derive.
      final derived = derivator.derive(
        hostKey: hostKey,
        params: envelope.kdf,
        salt: envelope.salt,
      );
      try {
        // Step 4: authenticate, and only then decode.
        final opened = cipher.open(
          key: derived,
          nonce: envelope.nonce,
          aad: envelope.aad,
          payload: envelope.payload,
        );
        try {
          return utf8.decode(opened);
        } on FormatException {
          // The plaintext bytes are not valid UTF-8. An
          // envelope this codec wrote cannot open to that, so the
          // stored text is not this format's output. A shape
          // statement, and it carries no content.
          throw _shape('The envelope opened to bytes that are not text.',
              detail: 'the plaintext is not valid UTF-8');
        }
      } finally {
        wipeVaultBuffer(derived);
      }
    } finally {
      wipeVaultBuffer(hostKey);
    }
  }

  /// The envelope text a plaintext of [plaintextBytes] UTF-8 bytes WOULD
  /// occupy, computed without requesting a key, deriving, or encrypting.
  ///
  /// Exact, not an estimate: the only variable-width part is the
  /// payload's base64, whose length follows from [plaintextBytes] plus the
  /// fixed [aisetVaultTagLength], and every other field is
  /// fixed-width text. A decorator over `AisetStorage` needs this to
  /// answer "will this document fit?" before it commits a write, since
  /// the stored text is strictly larger than the text the user edited.
  int envelopeTextBytesFor(int plaintextBytes) {
    if (plaintextBytes < 0) {
      throw ArgumentError.value(plaintextBytes, 'plaintextBytes', 'must not be negative');
    }
    return _renderEnvelope(
      kdf: kdf,
      salt: Uint8List(aisetVaultSaltLength),
      nonce: Uint8List(aisetVaultNonceLength),
      payload: Uint8List(plaintextBytes + aisetVaultTagLength),
    ).length;
  }

  /// Whether a plaintext of [plaintextBytes] UTF-8 bytes would still fit
  /// this codec's budget once encrypted. `true` when
  /// [maxEnvelopeTextBytes] is `null`.
  bool fitsBudget(int plaintextBytes) =>
      maxEnvelopeTextBytes == null || envelopeTextBytesFor(plaintextBytes) <= maxEnvelopeTextBytes!;

  void _checkBudget(String text) {
    final limit = maxEnvelopeTextBytes;
    if (limit == null) {
      return;
    }
    final size = utf8.encode(text).length;
    if (size > limit) {
      throw AisetVaultFailure(
        AisetVaultFailureKind.envelopeShape,
        AisetErrorCode.payloadTooLarge,
        'The encrypted envelope exceeds the size this vault accepts, so it was '
        'neither stored nor interpreted.',
        detail: 'envelope text is $size bytes, limit is $limit',
      );
    }
  }

  FutureOr<List<int>> _requestKey(
    AisetVaultKeyRequest key,
    AisetVaultKeyChallenge challenge,
  ) async {
    final List<int>? supplied;
    try {
      supplied = await key(challenge);
    } on AisetVaultFailure {
      // One of ours: propagates unchanged, so a codec refusal
      // is never relabelled as a host failure.
      rethrow;
    } on Object catch (error) {
      // A host callback that threw is the host's own failure, and
      // this codec's contract is that every refusal it makes is an
      // AisetVaultFailure. The detail names the cause's TYPE only, and a
      // value-carrying cause (a FormatException holds its input
      // string) is summarised rather than stored.
      throw AisetVaultFailure(
        AisetVaultFailureKind.keyUnavailable,
        AisetErrorCode.storageError,
        'The host could not supply a vault key.',
        detail: 'the key request threw ${error.runtimeType}',
        causeType: error.runtimeType.toString(),
      );
    }
    if (supplied == null || supplied.isEmpty) {
      throw AisetVaultFailure(
        AisetVaultFailureKind.keyUnavailable,
        AisetErrorCode.storageError,
        'No vault key is available, so nothing was read or written.',
        detail: supplied == null
            ? 'the key request answered null'
            : 'the key request answered a zero-length key',
      );
    }
    // A codec-owned copy: the wipe below must not zero an array the
    // host still relies on, and the host's list must not be the only
    // reference the KDF reads.
    return List<int>.from(supplied, growable: false);
  }

  Uint8List _draw(List<int> Function() draw, int width, String what) {
    final List<int> bytes;
    try {
      bytes = draw();
    } on Object catch (error) {
      // A randomness source that fails is a host
      // configuration problem, never a licence to write an
      // envelope with a reused salt: the codec refuses and stores
      // nothing.
      throw AisetVaultFailure(
        AisetVaultFailureKind.envelopeShape,
        AisetErrorCode.storageError,
        'The randomness source refused to supply a fresh $what, so nothing was '
        'written.',
        detail: 'the randomness source threw ${error.runtimeType}',
        causeType: error.runtimeType.toString(),
      );
    }
    if (bytes.length != width) {
      throw _shape(
        'The randomness source returned a $what of the wrong width.',
        detail: '$what is ${bytes.length} bytes, expected $width',
      );
    }
    return Uint8List.fromList(bytes);
  }
}
