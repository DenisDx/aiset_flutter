/// The AEAD seam: the authenticated cipher, with the shipped
/// AES-256-GCM shape as its production implementation.
part of 'vault_codec.dart';

/// Encrypts and authenticates one envelope's payload.
///
/// WHY THIS IS A SEAM AND NOT A PRIVATE CALL: the
/// shipped shape is verified against the published
/// AES-256-GCM known-answer cases, and a known-answer test is worth
/// nothing if it drives a copy of the implementation instead of
/// the implementation itself. Exposing the cipher is what lets the
/// vector test call the SAME code [AisetVaultCodec] calls, with the
/// vectors' own key, nonce and additional data.
///
/// It is also the second observation point for the
/// allow-list: a test can inject a cipher that
/// counts calls and prove that a rejected envelope never
/// reached the AEAD either.
///
/// Contract of the shipped shape:
///
/// * a [aisetVaultKeyLength]-byte key
///   (AES-256);
/// * a [aisetVaultNonceLength]-byte nonce (the 96-bit
///   GCM IV) and a [aisetVaultTagLength]-byte tag
///   (128 bits, the maximum);
/// * `seal` output is `ciphertext || tag`, which is exactly
///   the envelope's `cipher.ciphertext` field;
/// * the nonce-reuse and per-key message limits stated on
///   [AisetVaultCodec] are this shape's limits, not this
///   implementation's.
abstract interface class AisetVaultCipher {
  /// Seals [plaintext] and returns `ciphertext || tag`.
  ///
  /// Throws [AisetVaultFailure] of kind
  /// [AisetVaultFailureKind.envelopeShape] when [key] or [nonce] is not
  /// the width this shape requires: a wrong width is a
  /// caller bug, and encrypting with one anyway would produce an
  /// envelope that opens to nothing.
  Uint8List seal({
    required List<int> key,
    required List<int> nonce,
    required List<int> aad,
    required List<int> plaintext,
  });

  /// Opens a `ciphertext || tag` [payload] and returns the
  /// plaintext bytes.
  ///
  /// Every refusal is [AisetVaultFailureKind.integrity] —
  /// a payload too short to carry a tag, or a tag that does not verify —
  /// and a refusal never returns plaintext and never carries the
  /// plaintext, the ciphertext, the tag or a decoded field value.
  Uint8List open({
    required List<int> key,
    required List<int> nonce,
    required List<int> aad,
    required List<int> payload,
  });

  /// The production cipher: AES-256-GCM with a 96-bit nonce and a
  /// 128-bit tag, from `pointycastle`.
  static AisetVaultCipher aes256Gcm() => const _GcmVaultCipher();
}

/// The shipped cipher.
final class _GcmVaultCipher implements AisetVaultCipher {
  const _GcmVaultCipher();

  @override
  Uint8List seal({
    required List<int> key,
    required List<int> nonce,
    required List<int> aad,
    required List<int> plaintext,
  }) {
    _requireWidth(key, aisetVaultKeyLength, 'derived key');
    _requireWidth(nonce, aisetVaultNonceLength, 'nonce');
    final cipher = GCMBlockCipher(AESEngine())
      ..init(
        true,
        AEADParameters(
          KeyParameter(Uint8List.fromList(key)),
          aisetVaultTagLength * 8,
          Uint8List.fromList(nonce),
          Uint8List.fromList(aad),
        ),
      );
    // In encryption mode an AEAD block cipher returns
    // ciphertext||tag as one buffer.
    return cipher.process(Uint8List.fromList(plaintext));
  }

  @override
  Uint8List open({
    required List<int> key,
    required List<int> nonce,
    required List<int> aad,
    required List<int> payload,
  }) {
    _requireWidth(key, aisetVaultKeyLength, 'derived key');
    _requireWidth(nonce, aisetVaultNonceLength, 'nonce');
    if (payload.length < aisetVaultTagLength) {
      // Too short to even contain a tag, so nothing here can
      // authenticate. Reported as an integrity refusal rather
      // than a shape one: the shape check owns the field's
      // spelling, and the only fact a caller needs at
      // this point is "this payload does not open".
      //
      // An EMPTY ciphertext (payload exactly one tag) is NOT refused
      // here, because GCM itself accepts a zero-length plaintext and the
      // published AES-256-GCM vectors include that case: the cipher
      // implements GCM faithfully, and the format's STRICTER rule — an
      // envelope with no ciphertext is refused as a shape violation
      // before any key is derived — lives in the shape
      // check, which is where a format policy belongs.
      throw AisetVaultFailure(
        AisetVaultFailureKind.integrity,
        _kIntegrityCode,
        'The stored envelope is too short to carry an authentication tag.',
        detail: 'cipher payload is ${payload.length} bytes, a tag is '
            '$aisetVaultTagLength',
      );
    }
    final cipher = GCMBlockCipher(AESEngine())
      ..init(
        false,
        AEADParameters(
          KeyParameter(Uint8List.fromList(key)),
          aisetVaultTagLength * 8,
          Uint8List.fromList(nonce),
          Uint8List.fromList(aad),
        ),
      );
    try {
      return cipher.process(Uint8List.fromList(payload));
    } on Object {
      // One handler for every refusal the dependency can raise:
      // `InvalidCipherTextException` when the tag does not verify, and a
      // `RangeError` from inside its own buffering when the
      // input is inconsistent. A raw library exception
      // escaping this seam would be indistinguishable from a bug, and
      // no cause is attached: the codec's non-disclosure rule is easier
      // to audit when the seam can only ever produce its own text, and
      // naming "wrong key" separately from "edited byte" is information
      // this format does not have.
      throw AisetVaultFailure(
        AisetVaultFailureKind.integrity,
        _kIntegrityCode,
        'The stored envelope did not authenticate: the key is wrong, or the '
        'ciphertext or the authenticated framing was changed.',
        detail: 'aes-256-gcm tag check failed',
      );
    }
  }
}

/// The stable code an integrity refusal carries.
///
/// `VALIDATION_ERROR` is the closest of `SPEC.md` amendment 26's codes:
/// the envelope is a stored value that failed to validate against its own
/// authentication tag. `NOT_FOUND` would lie about a document that IS
/// present, and `STORAGE_ERROR` would blame the backend for what is a key
/// or content problem — and the decorator's required distinction between
/// ABSENCE, UNAVAILABILITY and NON-DECRYPTABILITY depends on this
/// being neither of those two.
const String _kIntegrityCode = AisetErrorCode.validationError;

/// The stable code a shape refusal carries: a bad argument about the
/// stored document, in `SPEC.md` amendment 26's vocabulary.
const String _kShapeCode = AisetErrorCode.badRequest;

void _requireWidth(List<int> bytes, int width, String what) {
  if (bytes.length != width) {
    throw AisetVaultFailure(
      AisetVaultFailureKind.envelopeShape,
      _kShapeCode,
      'The vault codec was called with a $what of the wrong width; nothing '
      'was encrypted or decrypted.',
      detail: '$what is ${bytes.length} bytes, expected $width',
    );
  }
}
