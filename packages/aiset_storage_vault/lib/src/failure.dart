/// The typed refusals of the vault codec.
part of 'vault_codec.dart';

/// Why a vault operation was refused.
///
/// The distinction is part of the interface because the caller's
/// recovery differs:
///
/// * [keyUnavailable] — the host could not or would not supply a key.
///   Nothing was read, written or corrupted; retry once the
///   user has provided a credential.
/// * [envelopeShape] — the stored text is not an acceptable
///   `aiset_vault_v1` envelope: not a JSON5 object, a wrong or missing
///   field, an unknown `format` or cipher id, a non-canonical base64
///   value, a wrong salt/nonce/tag length, or KDF cost parameters
///   outside the configured allow-list. This is refused BEFORE any key is
///   derived, so a hostile or corrupt envelope cannot force an
///   unbounded KDF (RFC 7914 §14 names exactly this denial-of-service
///   vector).
/// * [integrity] — the envelope is well-formed, a key was available and
///   the cost parameters were allowed, yet the GCM tag does not verify.
///   One code covers the whole indistinguishable class, because
///   that is the security fact: a wrong key, a changed ciphertext byte, a
///   rewritten nonce, a downgraded KDF cost and a swapped cipher id
///   are all "does not authenticate", and the codec must never
///   hint which one it was.
///
/// A stored document that cannot be interpreted is deliberately NOT
/// [keyUnavailable] and never a "no document" answer: `SPEC.md`
/// amendment 11 and the `AisetStorage` port keep absence, unavailability
/// and corruption apart (STO-05).
enum AisetVaultFailureKind {
  /// The host key provider refused, failed, or answered with no key.
  keyUnavailable,

  /// The stored text is not a valid, allowed envelope shape.
  envelopeShape,

  /// The envelope did not authenticate: wrong key, or any change to the
  /// ciphertext, the nonce, the salt, or the authenticated framing.
  integrity,
}

/// A refused vault operation (`SPEC.md` amendment 14: typed errors keep
/// Python-compatible codes).
///
/// Non-disclosure rule (`SEC-01`), applied to its hardest case: for this
/// codec the value whose content must never reach an error is the PLAINTEXT
/// itself. Therefore:
///
/// * [message] and [detail] are fixed, generated sentences built from field
///   NAMES, lengths and codes. They never contain the
///   plaintext, a derived key, a host key, the salt, the nonce, the
///   ciphertext, the tag, or the decoded text of an envelope field.
/// * [cause] is the underlying [Object] only when that object is itself
///   value-free. A [FormatException] — which carries the offending input
///   string — is never stored; a [TypeError] is replaced by nothing.
///   The one pointycastle failure that is stored,
///   `InvalidCipherTextException`, carries only a constant sentence that
///   names no content.
/// * [toString] prints the kind, the code and the detail. It deliberately
///   omits [cause], so a failure that reaches a log line
///   cannot leak through it either.
final class AisetVaultFailure implements Exception {
  /// Builds a refusal.
  ///
  /// [detail] must be generated text that quotes no stored, supplied or
  /// derived value; it is the place to say WHICH field or WHICH length was
  /// wrong, which is what a host needs to recover. [causeType] is the
  /// bare type name of an exception this layer wrapped.
  AisetVaultFailure(
    this.kind,
    this.code,
    this.message, {
    this.detail,
    this.causeType,
  });

  /// Which class of refusal this is.
  final AisetVaultFailureKind kind;

  /// The stable code, one of `AisetErrorCode`'s values:
  /// `BAD_REQUEST` for a shape or allow-list refusal,
  /// `VALIDATION_ERROR` for an integrity refusal,
  /// `STORAGE_ERROR` for an unavailable backend seen through this
  /// codec, or `PAYLOAD_TOO_LARGE` for an over-budget envelope.
  final String code;

  /// Short human-readable reason. Never a value.
  final String message;

  /// A short technical note for diagnostics: a field name, a
  /// length, or a value-free cause type. Never a value.
  final String? detail;

  /// A value-free description of the underlying failure, when one
  /// exists: the bare TYPE NAME of the exception this layer wrapped
  /// (e.g. `TimeoutException`), never the object itself and never a
  /// message it carries.
  ///
  /// This is what makes the non-disclosure rule auditable rather than
  /// a hope. An arbitrary exception object can carry anything —
  /// a [FormatException] carries its whole input string, a
  /// `TypeError` can print a offending value — and for THIS codec the value
  /// in circulation is the plaintext. So the raw cause is not
  /// retained at all: only the type name, which is
  /// what a host actually needs to route the failure.
  final String? causeType;

  /// The transport-neutral envelope form, shared with `AisetFailure`.
  /// [causeType] is deliberately left out of it: an envelope
  /// travels to a UI or a response body, where even a
  /// type name is noise.
  Map<String, Object?> toEnvelope() => {
        'ok': false,
        'error': {
          'code': code,
          'message': message,
          if (detail != null && detail!.isNotEmpty) 'detail': detail,
        },
      };

  @override
  String toString() => 'AisetVaultFailure(${kind.name}, $code)'
      ': $message${detail == null || detail!.isEmpty ? '' : ' [$detail]'}'
      '${causeType == null ? '' : ' cause: $causeType'}';
}
