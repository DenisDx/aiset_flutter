/// The fixed textual vocabulary of the `aiset_vault_v1` envelope.
///
/// This part holds no policy and performs no I/O: it is the byte-level
/// contract that the shape check, the KDF and the AEAD all draw on, so a
/// constant cannot drift between the authenticated framing and the stored
/// text.
part of 'vault_codec.dart';

/// The envelope's `format` field, and the version label of the
/// authenticated framing (`spec_aiset_extensions.md` A-F2).
const String aisetVaultFormatId = 'aiset_vault_v1';

/// The only accepted `kdf.id`.
const String aisetVaultKdfId = 'scrypt';

/// The only accepted `cipher.id`.
const String aisetVaultCipherId = 'aes-256-gcm';

/// The width of the scrypt salt, in bytes.
///
/// Fixed, not negotiable per envelope: a short or reused salt lets one
/// precomputed key serve many documents, which is the one job the salt has
/// (RFC 7914 §1, RFC 4086 §4).
const int aisetVaultSaltLength = 16;

/// The width of the AES-GCM nonce (IV), in bytes: the 96-bit width NIST SP
/// 800-38D §5.2.1.1 prefers, and the only width for which GCM derives its
/// initial counter without a GHASH pass over the IV.
const int aisetVaultNonceLength = 12;

/// The width of the AES-GCM authentication tag, in bytes: 128 bits,
/// the NIST SP 800-38D §5.2.2 maximum.
///
/// The shortest payload the format can carry is therefore
/// one tag plus one plaintext byte, and both the shape check and the
/// open path refuse anything shorter.
const int aisetVaultTagLength = 16;

/// The length of the key scrypt derives for AES-256, in bytes.
const int aisetVaultKeyLength = 32;

/// The domain label of the additional-authenticated-data framing, carrying
/// its own version.
///
/// It is the framing's first line, so these bytes can never collide
/// with the AAD of another scheme that happens to reuse these field names
/// under the same key.
const String aisetVaultAadLabel = 'aiset_vault_v1.aad.v1';

/// Encodes [bytes] as the canonical, padded, basic-alphabet base64 text the
/// envelope stores (RFC 4648 §4).
String encodeVaultBase64(List<int> bytes) => base64.encode(bytes);

/// Decodes envelope base64 text, returning `null` when [text] is not the
/// canonical form [encodeVaultBase64] would produce for those bytes.
///
/// Three refusals, all reported as `null`:
///
/// * an illegal character, or a length that is not a valid padded base64
///   group (the codec's [FormatException], swallowed here);
/// * a padded group whose unused low bits are non-zero: those bits
///   decode to nothing, so two different texts would yield the same
///   bytes;
/// * whitespace or any other decoration.
///
/// The second refusal is what makes the framing binding rather than
/// decorative: the authenticated data is built from the CANONICAL
/// re-encoding of the decoded bytes, so without this check a
/// spelling change that preserved the bytes would still
/// change the stored text and the re-derived framing. With it, such a text
/// is simply not a valid envelope.
///
/// When [expectedLength] is given, a result of a different width is also
/// `null` — the caller's "wrong width" and "not canonical base64" refusals
/// are one shape check.
Uint8List? decodeVaultBase64(String text, {int? expectedLength}) {
  final Uint8List bytes;
  try {
    bytes = base64.decode(text);
  } on FormatException {
    return null;
  }
  if (expectedLength != null && bytes.length != expectedLength) {
    return null;
  }
  if (encodeVaultBase64(bytes) != text) {
    return null;
  }
  return bytes;
}

/// The canonical authenticated framing of one envelope: the exact bytes used
/// as the AES-GCM additional-authenticated data.
///
/// The bytes are ASCII — one `name=value` line per covered field, each
/// line TERMINATED by `\n`, in this fixed order:
///
/// ```text
/// aiset_vault_v1.aad.v1
/// format=aiset_vault_v1
/// kdf.id=scrypt
/// kdf.n=32768
/// kdf.r=8
/// kdf.p=1
/// kdf.salt=<canonical base64 of the salt>
/// cipher.id=aes-256-gcm
/// cipher.nonce=<canonical base64 of the nonce>
/// ```
///
/// Every `\n` is a terminator, never a separator, so the concatenation is
/// injective: no field value can be re-split into a different set of
/// lines. Combined with the base64 alphabet — which contains
/// neither `\n` nor `=` — and the canonical decimal spelling of the
/// numbers, both enforced by the shape check, a covered field cannot be
/// shifted, merged, duplicated or truncated without changing these bytes.
///
/// Which fields are covered, and why, is the contract documented on
/// [_framingFor]. This function is only the layout.
List<int> vaultAadFraming({
  required String format,
  required String kdfId,
  required int n,
  required int r,
  required int p,
  required List<int> salt,
  required String cipherId,
  required List<int> nonce,
}) {
  final buffer = StringBuffer()
    ..writeln(aisetVaultAadLabel)
    ..writeln('format=$format')
    ..writeln('kdf.id=$kdfId')
    ..writeln('kdf.n=$n')
    ..writeln('kdf.r=$r')
    ..writeln('kdf.p=$p')
    ..writeln('kdf.salt=${encodeVaultBase64(salt)}')
    ..writeln('cipher.id=$cipherId')
    ..writeln('cipher.nonce=${encodeVaultBase64(nonce)}');
  return utf8.encode(buffer.toString());
}

/// Overwrites [buffer] with zeros.
///
/// This is the whole of the package's key-erasure primitive, and the
/// limit of the promise it supports is stated where the promise is made:
/// see the wipe contract on [AisetVaultCodec]. Under a garbage-collected
/// runtime, and especially under dart2js where a list may be copied or
/// backed by a JS structure, zeroing a buffer does NOT prove that no
/// other copy of those bytes is still reachable.
void wipeVaultBuffer(List<int>? buffer) {
  if (buffer == null) {
    return;
  }
  for (var i = 0; i < buffer.length; i++) {
    buffer[i] = 0;
  }
}
