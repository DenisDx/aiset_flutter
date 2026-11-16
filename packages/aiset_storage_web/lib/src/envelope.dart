/// The internal envelope and the shared primitives of both
/// Web adapters.
///
/// `SPEC.md` amendment 10 is explicit about the Web shapes:
/// storage keys include the app namespace and the document id,
/// the JSON5 source is stored as a string WITHOUT any
/// decode-encode reformatting, and where source and revision
/// need to move together they are stored as ONE consistent
/// envelope — localStorage MUST NOT claim multi-key
/// transactionality, so a single-key envelope is what makes one
/// write cover the whole update. The envelope is a JSON
/// OBJECT with the source under fixed keys, not a bare JSON
/// string: that keeps our container distinguishable from
/// foreign data, and an unknown object shape is corrupt rather
/// than silently accepted.
///
/// The revision rule (the port's contract):
/// [AisetStoredDocument.revision] is always
/// `sourceRevisionOfText(text)` — the core's `sha256:` token over
/// the stored TEXT bytes (BOM character included), the same
/// token `aiset_storage_io` computes, so a revision token
/// means one thing across all local adapters. The revision
/// persisted inside the envelope must equal the token recomputed from
/// the decoded text; a mismatch (a version this codec cannot
/// trust, or a hand-edited value) is
/// [AisetEnvelopeFailure.invalid], never a silently
/// re-hashed guess — an adapter that re-hashed on read could not
/// tell "the text is exactly what was committed" from
/// "the container was rebuilt around different bytes."
///
/// Amendment-3 note (verbatim text vs. the UTF-8 byte hash):
/// localStorage and IndexedDB hold JavaScript strings (UTF-16
/// code units), not UTF-8 bytes. The text round-trips verbatim
/// through the JSON container — the BOM character, CRLF
/// pairs, well-formed astral characters and the empty
/// document all come back unchanged (the round-trip test
/// pins them), and the revision is the core's UTF-8 hash of that
/// text. One consequence is stated openly:
/// Dart's `utf8.encode` replaces an UNPAIRED surrogate with
/// U+FFFD, so for a lone-surrogate string the byte hash is not
/// injective and the byte-exact round trip does not exist.
/// [candidateRefusal] refuses such candidates
/// (DECISION(unpaired-surrogates)); the CST never produces an
/// unpaired surrogate, so the refusal cannot bite a pipeline write.
///
/// `SPEC.md` amendment 11's "no document" classes stay
/// distinct through this codec plus the callers: a bare
/// string / array / wrong version / non-string source / mismatched
/// revision is `invalid` (corruption, not absence); a value that
/// is not JSON at all is `undecodable`; and "the key is not there"
/// is not this codec's concern at all — the adapter answers it,
/// with `NOT_FOUND`, before decoding anything.
library;

import 'dart:convert';

import 'package:aiset_core/aiset_core.dart';

/// The envelope format version this codec reads and writes.
const int kAisetEnvelopeVersion = 1;

/// The version key of the envelope object.
const String kAisetEnvelopeVersionKey = 'v';

/// The source-text key of the envelope object.
const String kEnvelopeTextKey = 'text';

/// The revision-token key of the envelope object.
const String kEnvelopeRevisionKey = 'rev';

/// The single object-store name of the IndexedDB adapter
/// (`SPEC.md` amendment 10: the Web identity is
/// namespace + document id; one store per app namespace keeps
/// one transaction serialization queue without multiplying
/// databases, DECISION(idb-identity-layout)).
const String kAisetStoreName = 'documents';

/// Why an envelope read failed, and what the adapter does about it.
enum AisetEnvelopeFailure {
  /// The container is not valid JSON. The adapter's `read` maps this
  /// to a thrown `STORAGE_ERROR` (the store was reached; its
  /// content could not be read).
  undecodable,

  /// The container is JSON but not a readable envelope of this
  /// codec's version: a bare string, an array, an unknown version, a
  /// missing or non-string source, or a revision that does not match
  /// the stored text.
  invalid,
}

/// An envelope read failure. Carries the [reason] and a short
/// [detail], never the stored text: a document's content does
/// not belong in an error report (`SPEC.md` amendment 26).
final class AisetEnvelopeException implements Exception {
  /// Creates the failure.
  const AisetEnvelopeException(this.reason, {this.detail = ''});

  /// Which kind of unreadable container this is.
  final AisetEnvelopeFailure reason;

  /// A short technical note for diagnostics. Never a value.
  final String detail;

  @override
  String toString() => 'AisetEnvelopeException(${reason.name}, $detail)';
}

/// One decoded envelope: the stored source text and the revision
/// persisted with it.
final class AisetEnvelope {
  /// Creates a decoded envelope.
  const AisetEnvelope({required this.sourceText, required this.revision});

  /// The verbatim source text, the string exactly as the adapter put
  /// it into the backend.
  final String sourceText;

  /// The revision persisted with the text, verified while decoding to
  /// equal `sourceRevisionOfText(sourceText)`, so a successful
  /// decode leaves the adapter nothing further to re-check.
  final String revision;
}

/// Encodes document [sourceText] into the stored envelope
/// string, computing the revision with the port's rule
/// (`sourceRevisionOfText`).
String envelopeFor(String sourceText) => encodeAisetEnvelope(
      sourceText: sourceText,
      revision: sourceRevisionOfText(sourceText),
    );

/// Encodes an envelope from an explicit [sourceText] and
/// [revision] (the primitive [envelopeFor] builds on; exposed so a
/// test can plant a container with a deliberately wrong revision to
/// pin the mismatch-is-corrupt rule).
///
/// The text rides as a JSON string, so every UTF-16 code unit
/// survives verbatim: the BOM character, CRLF pairs, astral
/// characters, and an empty document (`''`) — which is a
/// VALUE the store returns, distinct from the key being absent.
String encodeAisetEnvelope({required String sourceText, required String revision}) =>
    jsonEncode({
      kAisetEnvelopeVersionKey: kAisetEnvelopeVersion,
      kEnvelopeTextKey: sourceText,
      kEnvelopeRevisionKey: revision,
    });

/// Decodes an envelope [stored] value.
///
/// Throws [AisetEnvelopeException] with
/// [AisetEnvelopeFailure.undecodable] when [stored] is not valid JSON,
/// and with [AisetEnvelopeFailure.invalid] when it is JSON but not a
/// readable envelope of this codec's version — including the
/// revision-consistency rule of the library docs.
AisetEnvelope decodeAisetEnvelope(String stored) {
  final Object? decoded;
  try {
    decoded = jsonDecode(stored);
  } on FormatException catch (error) {
    throw AisetEnvelopeException(AisetEnvelopeFailure.undecodable, detail: error.message);
  }
  if (decoded is! Map) {
    // A bare string, number, array or `null` is not this
    // codec's container. Amendment 11: "not our envelope" is the
    // invalid-container class, never a re-parse of foreign text and
    // never "absent."
    throw const AisetEnvelopeException(AisetEnvelopeFailure.invalid,
        detail: 'the stored value is not an envelope object');
  }
  final version = decoded[kAisetEnvelopeVersionKey];
  if (version is! int || version != kAisetEnvelopeVersion) {
    throw AisetEnvelopeException(AisetEnvelopeFailure.invalid,
        detail: 'unsupported envelope version: $version');
  }
  final text = decoded[kEnvelopeTextKey];
  final revision = decoded[kEnvelopeRevisionKey];
  if (text is! String || revision is! String) {
    throw const AisetEnvelopeException(AisetEnvelopeFailure.invalid,
        detail: 'the envelope is missing its text or revision');
  }
  // The revision rule of the library docs: the persisted token must
  // be the token the core computes over these text bytes. This is a
  // consistency CHECK on read, not a re-hash on trust — a mismatch
  // is reported, never repaired.
  final expected = sourceRevisionOfText(text);
  if (revision != expected) {
    throw const AisetEnvelopeException(AisetEnvelopeFailure.invalid,
        detail: 'the persisted revision does not match the stored text');
  }
  return AisetEnvelope(sourceText: text, revision: revision);
}

/// Whether [sourceText] contains a UTF-16 surrogate that is not part
/// of a well-formed pair. Such a text has no stable UTF-8 byte
/// representation (`utf8.encode` replaces it with U+FFFD, verified by
/// execution on this SDK), so it cannot have a byte-exact round trip
/// or an injective byte-hash revision. A well-formed astral
/// character is a PAIR and passes.
bool textHasUnpairedSurrogate(String sourceText) {
  for (var i = 0; i < sourceText.length; i++) {
    final unit = sourceText.codeUnitAt(i);
    if (unit >= 0xD800 && unit <= 0xDBFF) {
      final next = i + 1 < sourceText.length ? sourceText.codeUnitAt(i + 1) : -1;
      if (next >= 0xDC00 && next <= 0xDFFF) {
        i++; // a well-formed pair
        continue;
      }
      return true;
    }
    if (unit >= 0xDC00 && unit <= 0xDFFF) {
      return true; // a lone low surrogate
    }
  }
  return false;
}

/// The pre-write candidate refusal shared by both adapters,
/// checked BEFORE any backend operation, so a refused candidate
/// can never damage the stored version (`SPEC.md` amendment 11:
/// "a valid document within the library limit may not fit the
/// chosen storage" is the backend's LATER refusal; the library
/// limit is enforced here, and the two are never conflated —
/// amendment 26's `PAYLOAD_TOO_LARGE` versus the quota mapping each
/// adapter does from its platform error).
///
/// Also refuses a candidate with an unpaired surrogate (the
/// byte-stability rule of the library docs). Returns the
/// `AisetCommitStatus.rejected` result to report, or `null` when the
/// candidate passes.
AisetCommitResult? candidateRefusal(String sourceText, Limits limits) {
  final size = utf8.encode(sourceText).length;
  if (size > limits.maxFileSize) {
    return AisetCommitResult(
      AisetCommitStatus.rejected,
      detail: 'the candidate exceeds the ${limits.maxFileSize}-byte limit ($size bytes)',
    );
  }
  if (textHasUnpairedSurrogate(sourceText)) {
    return const AisetCommitResult(
      AisetCommitStatus.rejected,
      detail: 'the candidate contains an unpaired surrogate, which has no '
          'byte-exact round trip and no injective revision',
    );
  }
  return null;
}

/// The stored text's size gate shared by both adapters' read
/// paths: the UTF-8 byte length of the SOURCE TEXT (the document
/// the user owns) against [Limits.maxFileSize]. The envelope's
/// JSON container overhead is our layout detail and is not
/// charged against the limit; the value is measured exactly as
/// the native-file adapter measures the file.
bool textWithinLimit(String sourceText, Limits limits) =>
    utf8.encode(sourceText).length <= limits.maxFileSize;

/// The localStorage key of one document:
/// `aiset/{namespace}/{documentId}` — the app [namespace] and the
/// [documentId] joined under the `aiset` scheme. The layout is our
/// design (`SPEC.md` amendment 10 requires only that the key carries
/// the namespace and the document id); no Python counterpart binds
/// these keys.
///
/// An empty or `/`-bearing component is rejected because the key
/// joins the two with `/`, and an ambiguous key would be one two
/// adapters cannot tell apart (DECISION(storage-key-layout)).
String webStorageKey({required String namespace, required String documentId}) {
  checkWebIdentityPart('namespace', namespace);
  checkWebIdentityPart('document id', documentId);
  return 'aiset/$namespace/$documentId';
}

/// The IndexedDB database name scheme: `aiset/{namespace}`,
/// one object store [kAisetStoreName], the document under the key
/// equal to the document id.
String webStoreDatabaseName(String namespace) {
  checkWebIdentityPart('namespace', namespace);
  return 'aiset/$namespace';
}

/// One component rule of the two schemes above.
void checkWebIdentityPart(String name, String value) {
  if (value.isEmpty || value.contains('/')) {
    throw AisetFailure(
      AisetErrorCode.badRequest,
      'The bootstrap $name must be non-empty and must not contain "/"',
    );
  }
}
