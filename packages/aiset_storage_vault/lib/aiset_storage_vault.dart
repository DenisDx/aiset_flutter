/// The public surface of `aiset_storage_vault`: the `aiset_vault_v1`
/// envelope codec.
///
/// One entry point, [AisetVaultCodec], plus the policy objects a host
/// configures it with, the seams it can replace, and the constants of the
/// envelope format.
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
/// ```
///
/// The codec never stores a key and never learns where the envelope
/// lives: it is a pure text transform. The `AisetStorage` decorator that
/// wraps it — the store plumbing, revisions, capabilities — is a
/// separate component.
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
