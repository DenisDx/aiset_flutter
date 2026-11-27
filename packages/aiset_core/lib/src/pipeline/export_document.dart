part of 'pipeline.dart';

/// What one [AisetService.exportDocument] call ended with: the external
/// copy's text and whether it is a secret-stripped copy.
///
/// Export never commits and never mutates stored state (`SPEC.md`
/// amendment 12: a successful export changes neither the revision, nor the
/// active settings, nor the authoritative source), so there is no
/// `stored`/`write` here. Like every other pipeline answer a refusal is a
/// value: [failure] carries the stable code and [sourceText] is `null`.
final class AisetExportResult {
  /// Creates an Export answer.
  AisetExportResult({
    required this.document,
    required this.secretStripped,
    this.sourceText,
    this.failure,
  });

  /// The registered document id the copy was made from.
  final String document;

  /// The exported source text, or `null` when nothing was exported: a
  /// permission refusal, a stored source this engine cannot re-splice, or a
  /// document whose root itself is a secret.
  final String? sourceText;

  /// Whether at least one `secret` node was omitted from the copy: the
  /// flag that labels the text a **secret-stripped copy** for the export
  /// UI (`SPEC_.md` amendment 45). False when the document carries no
  /// reachable secret, and always false on the `exportSecrets: true`
  /// form, which exports the source verbatim.
  final bool secretStripped;

  /// Why nothing was exported: a caller error (`NOT_FOUND`), a permission
  /// refusal (`FORBIDDEN`), a root that is itself a secret
  /// (`SECRET_ACCESS_DENIED`), or the stable code of a source the JSON5
  /// engine refuses (`PARSE_ERROR`, `BAD_REQUEST`,
  /// `COMMENT_PRESERVATION_CONFLICT`). `null` on a successful export.
  final AisetFailure? failure;

  /// The transport-neutral envelope. It carries the document id, a boolean
  /// and a code — never a configured value and never a text fragment.
  Map<String, Object?> toMap() => {
        'document': document,
        'exported': sourceText != null,
        'secretStripped': secretStripped,
        if (failure != null) 'failure': failure!.code,
      };

  @override
  String toString() =>
      'AisetExportResult($document, secretStripped: $secretStripped'
      ', source: ${sourceText == null ? 'withheld' : 'present'}'
      '${failure == null ? '' : ', failure: ${failure!.code}'})';
}

// -- the Export omission helpers ----------------------------------------------

/// The omission transform of [AisetService.exportDocument]: [source] with
/// every `secret` node and its whole subtree spliced out (`SPEC_.md`
/// amendment 45; SEC-03).
///
/// The omission is a CST DELETION, not a re-encoding: each outermost secret
/// is removed with `applyRemove`, so the comments, placeholders and
/// formatting of the remaining parts survive byte for byte (amendment 12),
/// and the secret key is ABSENT rather than replaced by a placeholder, star
/// string or null — which is exactly what lets a later merged import leave
/// the local secret alone. A copy that becomes incomplete for the
/// descriptor — a `required` secret is now absent — is
/// deliberately NOT fixed up; validation is the authority on that and
/// [secretStripped] tells the UI to label the copy.
///
/// Whether a position is a secret is answered by
/// [governingNode] — the service's ONE
/// descriptor-inherited secret resolution, injected here so the
/// omission and the SEC-01 read surfaces can never disagree about which
/// node is secret.
///
/// A refusal — an unparseable source, a root that is itself
/// secret, a splice the engine will not perform — exports
/// NOTHING and is returned as [failure]; the loop never
/// returns a partially stripped text.
({String? text, bool secretStripped, AisetFailure? failure}) _exportOmittedSource({
  required String source,
  required String origin,
  required DescriptorNode? Function(String pointer) governingNode,
}) {
  if (governingNode('')?.secret ?? false) {
    return (
      text: null,
      secretStripped: false,
      failure: AisetFailure(
        AisetErrorCode.secretAccessDenied,
        'The document itself is a secret subtree; omission has nothing to export',
      ),
    );
  }
  var out = source;
  var stripped = false;
  while (true) {
    final Json5Document document;
    try {
      document = Json5Document(out, origin: origin);
    } on Json5SourceException catch (error) {
      return (
        text: null,
        secretStripped: false,
        failure: AisetFailure(error.code, 'The stored source is not exportable',
            issues: [AisetIssue(rule: 'parse', path: '', message: error.message)]),
      );
    }
    final pointer = _firstSecretPointer(document, governingNode);
    if (pointer == null) break;
    final failure = _omitSecretSubtree(document, pointer, (text) => out = text);
    if (failure != null) {
      return (text: null, secretStripped: false, failure: failure);
    }
    stripped = true;
  }
  return (text: out, secretStripped: stripped, failure: null);
}

/// The outermost pointer of [document] whose governing node resolves
/// `secret: true`, or `null` when the text holds none.
///
/// The compiler inherits `secret` into every descendant, so the
/// first hit in document order is the outermost secret subtree, and
/// dropping it takes everything nested under it with it — the same
/// outermost-first rule the SEC-01 candidate projection follows in
/// [_firstInaccessibleSecret]. An undeclared key is answered by its
/// parent's governance, so an extra key under a secret subtree goes
/// with it.
String? _firstSecretPointer(
    Json5Document document, DescriptorNode? Function(String pointer) governingNode) {
  for (final pointer in document.paths()) {
    if (pointer.isEmpty) continue;
    if (governingNode(pointer)?.secret ?? false) return pointer;
  }
  return null;
}

/// Splices the member at [pointer] out of [document] and hands the
/// resulting text to [replace], or returns the refusal.
///
/// A splice that changed nothing would silently leave the secret in the
/// copy, so it is refused with `INTERNAL_ERROR` rather than exported.
/// The code of a refused splice is the JSON5 engine's own stable code; the
/// omission path never rewrites a secret, only deletes.
AisetFailure? _omitSecretSubtree(
    Json5Document document, String pointer, void Function(String text) replace) {
  final String text;
  try {
    text = document.applyRemove(pointer);
  } on Json5SourceException catch (error) {
    return AisetFailure(
      error.code,
      'The secret subtree at \'$pointer\' could not be omitted',
      detail: 'pointer=$pointer',
      issues: [AisetIssue(rule: 'export_omission', path: pointer, message: error.message)],
    );
  }
  if (text == document.text) {
    return AisetFailure(
      AisetErrorCode.internalError,
      'The secret subtree at \'$pointer\' could not be omitted',
      detail: 'pointer=$pointer',
    );
  }
  replace(text);
  return null;
}
