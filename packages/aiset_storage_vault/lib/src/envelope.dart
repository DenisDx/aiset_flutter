/// The envelope's own text shape: the host-side parse with the
/// allow-list gate, and the stored rendering.
part of 'vault_codec.dart';

/// One `aiset_vault_v1` envelope whose SHAPE has been accepted.
///
/// This type IS the reference's host-side thin validator. D3 of
/// `spec_aiset_extensions.md` places the envelope-shape check in the
/// host layer above the store (format version, KDF id and
/// params, cipher, nonce), and the settings engine keeps its own
/// promise independently: it never parses this text and reports
/// `ValidationAuthority.none` for the stored document. Both statements
/// stay true because the checks below belong to a host
/// component, not to the engine.
///
/// An instance means the text was a JSON5 object with exactly the v1 field
/// set, canonical base64 at the exact widths, and a KDF cost triple
/// inside the configured [AisetVaultKdfAllowList]. It does NOT mean the
/// envelope authenticated: that is [AisetVaultCodec.decode]'s decision
/// and it can still fail.
///
/// The object holds envelope metadata and the stored payload. It never
/// holds the plaintext, a derived key, or a host key.
final class AisetVaultEnvelope {
  /// Creates a validated envelope.
  ///
  /// Internal: the only public route to one is
  /// [AisetVaultCodec.decode], which enforces the shape.
  const AisetVaultEnvelope._({
    required this.kdf,
    required this.salt,
    required this.nonce,
    required this.payload,
  });

  /// The scrypt cost triple the envelope asks for. Already checked against
  /// the allow-list, so deriving it is a known, bounded cost.
  final AisetVaultKdfParams kdf;

  /// The KDF salt, exactly [aisetVaultSaltLength] bytes.
  final Uint8List salt;

  /// The GCM nonce, exactly [aisetVaultNonceLength] bytes.
  final Uint8List nonce;

  /// The stored `cipher` payload: the AES-256-GCM ciphertext followed by
  /// its [aisetVaultTagLength]-byte tag. Always longer than the tag,
  /// because an empty plaintext is refused on write.
  final Uint8List payload;

  /// The authenticated framing of THIS envelope: the exact bytes its
  /// payload was sealed under, and the exact bytes a
  /// re-encode of the same plaintext under the same salt and nonce
  /// would seal under.
  List<int> get aad => _framingFor(kdf: kdf, salt: salt, nonce: nonce);
}

/// THE AAD CONTRACT: which bytes the GCM additional-authenticated
/// data of an `aiset_vault_v1` envelope covers.
///
/// The reference specifies the envelope's FIELD LAYOUT and stops there
/// (`spec_aiset_extensions.md` A-F2), so this function is the normative
/// statement of a decision the format leaves open. It is
/// restated in the package README; a change here is a change to the
/// format, not a refactor.
///
/// Covered, in this order, as terminated `name=value` lines of
/// [vaultAadFraming]:
///
/// * the domain label [aisetVaultAadLabel], so this framing can never
///   collide with another scheme's AAD under the same key;
/// * `format` — a v2 envelope cannot be opened as v1 under the same key;
/// * `kdf.id`, `kdf.n`, `kdf.r`, `kdf.p` — the whole cost triple.
///   Covering it is what stops an attacker who can rewrite stored text from
///   downgrading the work factor a future unlock will pay. The
///   allow-list bounds WHAT may be derived; the AAD bounds WHO may ask
///   for it. Those are different guarantees and one does not
///   substitute for the other;
/// * `kdf.salt` — a salt swap would silently re-key the same ciphertext
///   under a different derived key, which is an attack on
///   authenticity, not just confidentiality;
/// * `cipher.id` — so the AES-256-GCM guarantee cannot be downgraded by
///   renaming the cipher while leaving the tag intact;
/// * `cipher.nonce` — nonce substitution under one key is the catastrophic
///   GCM failure, so the stored nonce must not be attacker-writable.
///
/// NOT covered:
///
/// * `cipher.ciphertext`, because GCM authenticates the ciphertext as it
///   encrypts it. Listing it would add nothing, and would additionally
///   make the base64 SPELLING of the payload load-bearing for the tag on
///   top of the stored text.
///
/// Consequences, each pinned by a named test:
///
/// * tampering with any covered field, or with the canonical
///   spelling of its value, is an [AisetVaultFailureKind.integrity]
///   refusal — never a silently different plaintext;
/// * the encode side and the decode side compute this framing
///   through this one function, so "the writer framed differently from the
///   reader" is structurally impossible rather than merely
///   unlikely;
/// * because the framing is fixed and the tag covers it, a codec that
///   accepted a cheaper `n` would still fail the tag check. The
///   allow-list is what refuses such an envelope BEFORE any key is
///   requested or derived, so the DoS guarantee does not depend on
///   this framing at all.
List<int> _framingFor({
  required AisetVaultKdfParams kdf,
  required List<int> salt,
  required List<int> nonce,
}) =>
    vaultAadFraming(
      format: aisetVaultFormatId,
      kdfId: aisetVaultKdfId,
      n: kdf.n,
      r: kdf.r,
      p: kdf.p,
      salt: salt,
      cipherId: aisetVaultCipherId,
      nonce: nonce,
    );

/// Reads [text] as an `aiset_vault_v1` envelope.
///
/// Every refusal is an [AisetVaultFailure] of kind
/// [AisetVaultFailureKind.envelopeShape] whose detail names the FIELD
/// and never its content, and every one of them happens before a key is
/// requested or derived — see [AisetVaultCodec.decode] for the order of
/// operations that makes that a guarantee rather than a coincidence.
///
/// [allowList] decides which KDF cost triple survives. It is a parameter
/// rather than a global so one parse path serves a host with a narrower
/// policy.
AisetVaultEnvelope _parseEnvelope(String text, AisetVaultKdfAllowList allowList) {
  final Json5Document document;
  try {
    document = Json5Document(text, origin: 'vault envelope');
  } on Json5ParseException {
    // The parse exception's message quotes the offending token, which for
    // a corrupt envelope can be a slice of stored text, so the cause is
    // summarised rather than carried. SEC-01's rule that a message never
    // contains a configured value applies with full force here: the value
    // in question is the plaintext.
    throw _shape('The stored text is not JSON5, so it cannot be an '
        '$aisetVaultFormatId envelope.', detail: 'json5 parse refused');
  }

  final root = document.root;
  if (root is! ObjectNode) {
    throw _shape('The envelope is not a JSON5 object.',
        detail: 'root value is ${_shapeOf(root)}');
  }

  final fields = _members(root);
  _requireFields(fields, const ['format', 'kdf', 'cipher'], '');

  final format = _requireText(fields['format']!, 'format');
  if (format != aisetVaultFormatId) {
    throw _shape('The envelope declares an unsupported format.',
        detail: 'format is not "$aisetVaultFormatId"');
  }

  final kdfNode = fields['kdf']!;
  if (kdfNode is! ObjectNode) {
    throw _shape('The envelope\'s kdf block is not an object.',
        detail: 'kdf is ${_shapeOf(kdfNode)}');
  }
  final kdfFields = _members(kdfNode);
  _requireFields(kdfFields, const ['id', 'n', 'r', 'p', 'salt'], 'kdf');

  final kdfId = _requireText(kdfFields['id']!, 'kdf.id');
  if (kdfId != aisetVaultKdfId) {
    throw _shape('The envelope declares an unsupported key-derivation function.',
        detail: 'kdf.id is not "$aisetVaultKdfId"');
  }
  final n = _requireInt(kdfFields['n']!, 'kdf.n');
  final r = _requireInt(kdfFields['r']!, 'kdf.r');
  final p = _requireInt(kdfFields['p']!, 'kdf.p');
  final salt = _requireBase64(kdfFields['salt']!, 'kdf.salt', aisetVaultSaltLength);

  final cipherNode = fields['cipher']!;
  if (cipherNode is! ObjectNode) {
    throw _shape('The envelope\'s cipher block is not an object.',
        detail: 'cipher is ${_shapeOf(cipherNode)}');
  }
  final cipherFields = _members(cipherNode);
  _requireFields(cipherFields, const ['id', 'nonce', 'ciphertext'], 'cipher');

  final cipherId = _requireText(cipherFields['id']!, 'cipher.id');
  if (cipherId != aisetVaultCipherId) {
    throw _shape('The envelope declares an unsupported cipher.',
        detail: 'cipher.id is not "$aisetVaultCipherId"');
  }
  final nonce =
      _requireBase64(cipherFields['nonce']!, 'cipher.nonce', aisetVaultNonceLength);
  final payload = _requireBase64(cipherFields['ciphertext']!, 'cipher.ciphertext', null,
      minLength: aisetVaultTagLength + 1);

  // THE ALLOW-LIST GATE, and the last line of the shape check. It is
  // still ahead of every use of a key, so a hostile envelope can neither
  // make this process run an unbounded scrypt (RFC 7914 §14) nor make it
  // ASK THE HOST FOR A KEY at all.
  final params = AisetVaultKdfParams(n: n, r: r, p: p);
  if (!allowList.contains(params)) {
    throw _shape(
      'The envelope asks for a key-derivation cost this host does not allow, '
      'so no key was requested and none was derived.',
      detail: 'kdf cost $n/$r/$p is outside the allowed set',
    );
  }

  return AisetVaultEnvelope._(kdf: params, salt: salt, nonce: nonce, payload: payload);
}

/// Renders the stored envelope text for one freshly sealed payload.
///
/// The output is strict JSON, which is a subset of the JSON5 the storage
/// layer speaks: double-quoted keys and strings, no comments, no trailing
/// comma, one line. Compact on purpose — the envelope is what the quota is
/// measured over, so every byte of framing here is a byte the store must
/// hold.
///
/// The field order is fixed and equals the framing's order, so a text diff
/// of two envelopes of one document reads as the two changed random
/// fields rather than as a re-ordering.
String _renderEnvelope({
  required AisetVaultKdfParams kdf,
  required List<int> salt,
  required List<int> nonce,
  required List<int> payload,
}) =>
    '{"format":"$aisetVaultFormatId",'
    '"kdf":{"id":"$aisetVaultKdfId","n":${kdf.n},"r":${kdf.r},"p":${kdf.p},'
    '"salt":"${encodeVaultBase64(salt)}"},'
    '"cipher":{"id":"$aisetVaultCipherId","nonce":"${encodeVaultBase64(nonce)}",'
    '"ciphertext":"${encodeVaultBase64(payload)}"}}';

// -- field readers ---------------------------------------------------------

/// The members of [node], keyed by label.
///
/// `aiset_core`'s JSON5 parser already refuses a duplicate
/// object key ("an ambiguous key is never edited"), so a second reading of
/// one label cannot reach this map; the shape check relies on that
/// and a test pins the duplicate-key refusal explicitly.
Map<String, ValueNode> _members(ObjectNode node) => {
      for (final member in node.members) member.key.label: member.value,
    };

void _requireFields(Map<String, ValueNode> fields, List<String> required, String path) {
  final present = fields.keys.toSet();
  for (final name in required) {
    if (!present.contains(name)) {
      throw _shape('The envelope is missing a required field.',
          detail: 'field "${_dotted(path, name)}" is absent');
    }
  }
  for (final name in present) {
    if (!required.contains(name)) {
      throw _shape('The envelope carries a field the $aisetVaultFormatId format does not define.',
          detail: 'field "${_dotted(path, name)}" is unknown');
    }
  }
}

String _dotted(String path, String name) => path.isEmpty ? name : '$path.$name';

/// A value's SHAPE as a word, never its content.
///
/// Error details must be able to say "the salt field held a number"
/// without saying which number, and must not be able to
/// echo a string value by accident.
String _shapeOf(ValueNode node) => switch (node) {
      StringNode() => 'text',
      NumberNode() => 'number',
      BooleanNode() => 'boolean',
      NullNode() => 'null',
      TemplateNode() => 'template',
      ObjectNode() => 'object',
      ArrayNode() => 'array',
    };

String _requireText(ValueNode node, String field) {
  if (node is StringNode) {
    if (node.hasPlaceholder) {
      // A `${VAR}` inside an envelope field is not a value:
      // it is an unsubstituted placeholder that would otherwise be sealed
      // and re-opened as if it were literal text.
      throw _shape('An envelope field is a template placeholder, not a value.',
          detail: 'field "$field" is a placeholder');
    }
    return node.value;
  }
  throw _shape('An envelope field is not text.',
      detail: 'field "$field" is ${_shapeOf(node)}');
}

int _requireInt(ValueNode node, String field) {
  if (node is! NumberNode) {
    throw _shape('An envelope field is not a number.',
        detail: 'field "$field" is ${_shapeOf(node)}');
  }
  final value = node.value;
  // `aiset_core`'s parser hands an `int` for an
  // in-range literal, a `BigInt` for a wider decimal integer and a
  // `double` for any fractional or exponent form. The
  // envelope stores plain integers, so only the first is acceptable.
  if (value is! int) {
    throw _shape('An envelope field is not an integer.',
        detail: 'field "$field" is a ${value.runtimeType}');
  }
  if (value <= 0) {
    throw _shape('An envelope field must be a positive integer.',
        detail: 'field "$field" must be greater than zero');
  }
  if (node.raw != value.toString()) {
    // Canonical decimal form only: `0x8000` and `32768.0` are both 32768
    // to a value comparison, and a non-canonical spelling would
    // let two texts describe one KDF cost while
    // differing as stored bytes. The AAD is built from
    // the canonical re-rendering, so this refusal is the
    // shape half of that guarantee.
    throw _shape('An envelope field is not written in canonical decimal form.',
        detail: 'field "$field" must be written as $value');
  }
  return value;
}

Uint8List _requireBase64(ValueNode node, String field, int? exactLength,
    {int minLength = 0}) {
  final text = _requireText(node, field);
  final bytes = decodeVaultBase64(text, expectedLength: exactLength);
  if (bytes == null) {
    throw _shape(
      'An envelope field is not canonical base64 at the width the format requires.',
      detail: exactLength == null
          ? 'field "$field" is not canonical base64 of at least $minLength bytes'
          : 'field "$field" is not canonical base64 of exactly $exactLength bytes',
    );
  }
  if (bytes.length < minLength) {
    throw _shape('An envelope field is shorter than the format allows.',
        detail: 'field "$field" must hold at least $minLength bytes');
  }
  return bytes;
}

AisetVaultFailure _shape(String message, {required String detail}) => AisetVaultFailure(
      AisetVaultFailureKind.envelopeShape,
      _kShapeCode,
      message,
      detail: detail,
    );
