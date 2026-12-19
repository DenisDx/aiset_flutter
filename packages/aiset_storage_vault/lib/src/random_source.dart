/// The injected randomness seam of the vault codec.
part of 'vault_codec.dart';

/// A source of unpredictable bytes for [AisetVaultCodec.encode].
///
/// Every envelope needs a FRESH salt and a FRESH nonce, and both must be
/// unpredictable:
///
/// * an AES-GCM nonce that repeats under one derived key destroys the
///   confidentiality AND the authenticity of the messages under
///   that key+nonce pair — see the randomness contract on
///   [AisetVaultCodec];
/// * a repeated salt makes two envelopes of the same plaintext derive
///   the same key, which defeats the one property scrypt's salt exists
///   to provide (RFC 7914 §1).
///
/// The production default is [AisetVaultRandom.secure]. The seam exists
/// because that default cannot be tested: a test must know the salt and the
/// nonce in advance to pin that each landed in its own envelope field, and it
/// must be able to prove that two encodes of the same plaintext differ. An
/// implementation supplied by the test does both, without changing
/// what production runs.
///
/// A host-supplied implementation MUST return fresh, unpredictable bytes on
/// every call. Nothing in this package can enforce that of a custom
/// source — it is the host's obligation, and a reused nonce is
/// not detectable after the fact. A source that cannot supply
/// bytes SHOULD throw: the codec refuses the write rather than
/// inventing a fallback.
abstract interface class AisetVaultRandom {
  /// The next salt to put in an envelope: exactly
  /// [aisetVaultSaltLength] bytes.
  List<int> nextSalt();

  /// The next nonce to put in an envelope: exactly
  /// [aisetVaultNonceLength] bytes.
  List<int> nextNonce();

  /// The production default: `dart:math`'s cryptographically secure
  /// generator, seeded from the platform entropy source.
  ///
  /// Works on the Dart VM, in a Flutter app and in a browser build; it is
  /// exercised on the web path by `dart test -p node`, since `Random.secure`
  /// resolves to the platform CSPRNG there too.
  static AisetVaultRandom secure() => _SecureVaultRandom();
}

/// The production source: one `Random.secure()` instance, read forward-only
/// and never re-seeded.
final class _SecureVaultRandom implements AisetVaultRandom {
  _SecureVaultRandom() : _random = Random.secure();

  final Random _random;

  @override
  List<int> nextSalt() => _bytes(aisetVaultSaltLength);

  @override
  List<int> nextNonce() => _bytes(aisetVaultNonceLength);

  List<int> _bytes(int length) =>
      List<int>.generate(length, (_) => _random.nextInt(256), growable: false);
}
