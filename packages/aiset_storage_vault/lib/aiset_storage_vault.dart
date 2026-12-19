/// The public surface of `aiset_storage_vault`: the `aiset_vault_v1`
/// envelope codec and the encrypting storage decorator built on it.
///
/// Two entry points. [AisetVaultCodec] is the pure text
/// transform, plus the policy objects a host configures it with, the seams
/// it can replace, and the constants of the envelope format.
/// [AisetVaultStorage] is the `AisetStorage` decorator that puts that
/// codec in front of any store, so the store holds only envelope text and
/// the settings engine keeps reading and writing ordinary source text.
///
/// ```dart
/// final codec = AisetVaultCodec(
///   allowList: AisetVaultKdfAllowList.referenceOnly,
/// );
///
/// // What the store holds is an opaque line of envelope text.
/// final envelope = await codec.encode(
///   sourceText,
///   key: (challenge) => hostVaultKey(),
/// );
/// final source = await codec.decode(
///   envelope,
///   key: (challenge) => hostVaultKey(),
/// );
///
/// // Or hand the codec to the storage port and forget about
/// // envelopes: the store below never sees the plaintext.
/// final storage = AisetVaultStorage(
///   inner: AisetNativeFileStorage(path),
///   codec: codec,
///   key: (challenge) => hostVaultKey(),
/// );
/// ```
///
/// Neither class stores a key: the codec holds no key material in
/// any field and the decorator holds only the host's
/// callback. What the decorator adds on top of the codec is the store
/// plumbing — the inner revision forwarded verbatim, the `vault_*`
/// provenance token, the envelope-sized quota and the
/// capability declaration.
library;

export 'src/vault_codec.dart'
    show
        AisetVaultCipher,
        AisetVaultCodec,
        AisetVaultEnvelope,
        AisetVaultFailure,
        AisetVaultFailureKind,
        AisetVaultKdfAllowList,
        AisetVaultKdfParams,
        AisetVaultKeyChallenge,
        AisetVaultKeyDerivator,
        AisetVaultKeyPurpose,
        AisetVaultKeyRequest,
        AisetVaultRandom,
        aisetVaultAadLabel,
        aisetVaultScrypt,
        aisetVaultScryptCeiling,
        aisetVaultCipherId,
        aisetVaultFormatId,
        aisetVaultKdfId,
        aisetVaultKeyLength,
        aisetVaultNonceLength,
        aisetVaultSaltLength,
        aisetVaultTagLength,
        decodeVaultBase64,
        encodeVaultBase64,
        vaultAadFraming,
        wipeVaultBuffer;
export 'src/vault_storage.dart' show AisetVaultStorage;
