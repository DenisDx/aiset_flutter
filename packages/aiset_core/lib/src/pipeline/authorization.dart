part of 'pipeline.dart';

// INVARIANT (sensitive source, `spec_aiset_extensions.md` D4): this library
// refuses an inaccessible raw source rather than emitting a redacted copy —
// `AisetSnapshot.sourceText` answers `SECRET_ACCESS_DENIED` — so no read,
// view or export path produces a redaction marker. A caller that shows a
// redacted representation to a user and accepts that text back as input must
// not persist it as an original: [_refuseRedactionMarker] is the one gate that
// rejects the sentinel in an object-key position. It is hostile-input
// rejection, not a redaction feature.

/// The authorization of one staged operation
/// (`SPEC.md` amendments 4, 7, 8 and 9, SEC-01).
///
/// Permissions and restrictions for `required`, `const`, `read_only`,
/// `secret` and fixed children carry over from the descriptor, and they are
/// checked against the document as it stands at that point in the batch, so an
/// operation cannot address a position a previous operation of the same batch
/// has not created.
///
/// Two kinds of refusal come out of this code and the difference is
/// observable:
///
/// * an [AisetVeto] is a problem with the operation itself — an undeclared
///   path, a key the grammar does not permit, a malformed pointer, a blank
///   `value_text`. The batch reports it as one `operation` issue naming the
///   operation's 1-based position, and the whole batch is refused.
/// * an [AisetFailure] is a denial of the actor's rights — `FORBIDDEN` for a
///   `required`/`const`/`read_only`/fixed node, `SECRET_ACCESS_DENIED` for a
///   secret subtree. That code is the answer of the whole call, because it is
///   about who is asking and not about what the document declares.
///
/// A batch that addresses a secret path is refused
/// whole and redacted: neither the issue list nor the audit
/// record repeats the submitted text
/// (`SPEC.md` amendments 6 and 26).
/// The reason one staged operation was refused.
///
/// [preservationConflict] marks the one refusal that must be answered with
/// `COMMENT_PRESERVATION_CONFLICT` rather than with a generic validation
/// error, so the UI can offer a re-serialization path instead of a
/// "wrong value" message (`SPEC.md` amendments 3 and 26).
final class AisetVeto implements Exception {
  /// Creates an operation refusal.
  AisetVeto(this.message, {this.preservationConflict = false});

  /// The short reason, reported inside the `operation` issue. It never
  /// contains a submitted value.
  final String message;

  /// Whether the refusal is a comment preservation conflict.
  final bool preservationConflict;

  @override
  String toString() => 'AisetVeto: $message';
}

/// Authorizes and applies one [operation] to [text].
///
/// [text] is the document AS IT STANDS at this point in the batch, so
/// every protection question — the addressed position, the submitted
/// subtree, an edit against a creation — is asked about the state the
/// previous operation left behind, which is what `SPEC.md` §12 requires
/// ("later operations see earlier ones"; the restrictions are checked
/// against the document as it stands). The reference does the same, rebuilding
/// its `before` document from the running text for every operation
/// (`service.py` `_apply_to_candidate`).
String _applyAuthorized(
  String text,
  AisetOperation operation,
  AisetDocumentRegistration registration,
  Principal principal,
) {
  final descriptor = registration.descriptor;
  final document = Json5Document(text, origin: registration.documentId);
  if (operation.unknownName != null) {
    throw AisetVeto('Unknown operation \'${operation.unknownName}\'');
  }
  // The append token belongs to `add` and to nothing else: every other
  // operation naming `/…/-` is refused here, the same central rule
  // the executed baseline applies before an operation ever reaches a pointer
  // lookup (`SPEC.md` amendment 8).
  if (operation.kind != AisetOperationKind.add && operation.path.endsWith('/$appendMarker')) {
    throw AisetVeto('The append token is only valid for an add operation');
  }
  switch (operation.kind) {
    case AisetOperationKind.set:
      final valueText = _requireValueText(operation);
      _authorizeWrite(document, descriptor, operation.path, valueText, principal);
      return _splice(document, () => document.applySet(operation.path, valueText));

    case AisetOperationKind.add:
      final valueText = _requireValueText(operation);
      _authorizeAdd(document, descriptor, operation.path, principal);
      // The name the operation creates is asked by `_authorizeAdd`
      // (last, after the rights answers); the KEYS INSIDE the
      // submitted value are asked here with the same walk `set`
      // makes, so the same pasted blob cannot enter through
      // `add` after being refused by `set`.
      _refuseCreatedMarkerKeys(document, _addedPosition(document, operation.path), valueText);
      return _splice(document, () => document.applyAdd(operation.path, valueText));

    case AisetOperationKind.remove:
      final (:parentPointer, :token) = splitPointer(operation.path);
      if (!addressesNode(document, operation.path)) {
        throw AisetVeto('Path \'${operation.path}\' does not exist');
      }
      final node = _governedNode(descriptor, operation.path,
          parentPointer: parentPointer, token: token);
      _authorizeRemoval(node, _parentNode(descriptor, parentPointer), operation.path,
          token: token, principal: principal);
      return _splice(document, () => document.applyRemove(operation.path));

    case AisetOperationKind.drop:
      _authorizeDrop(descriptor, document, operation.path, principal);
      return _splice(document, () => document.applyRemove(operation.path));

    case AisetOperationKind.move:
      _authorizeMove(descriptor, document, operation, principal);
      return _splice(
          document, () => document.applyMove(operation.from ?? '', operation.path));

    case AisetOperationKind.rename:
      return _applyRename(document, descriptor, principal, operation);
  }
}

String _applyRename(
  Json5Document document,
  CompiledDescriptor descriptor,
  Principal principal,
  AisetOperation operation,
) {
  final newKey = operation.to;
  final (:parentPointer, :token) = splitPointer(operation.path);
  if (!addressesNode(document, operation.path)) {
    throw AisetVeto('Path \'${operation.path}\' does not exist');
  }
  final parent = _nodeAtOrThrow(descriptor, parentPointer);
  if (parent.type != 'object') throw AisetVeto('Only object keys can be renamed');
  final node = descriptor.nodeAt(operation.path) ?? _arrayItemFallback(parent, token);
  if (node == null) {
    throw AisetVeto('Path \'${operation.path}\' is not declared by the descriptor');
  }
  // The node protections are answered before the argument check: the
  // executed baseline refuses a rename of a required/read-only/const/fixed
  // node with FORBIDDEN even when the `to` key is empty, so
  // the value of the rename never hides who is not allowed to do it.
  if (node.required) {
    throw AisetFailure(AisetErrorCode.forbidden,
        'Path \'${operation.path}\' is required and cannot be renamed');
  }
  if (node.readOnly) {
    throw AisetFailure(
        AisetErrorCode.forbidden, 'Path \'${operation.path}\' is read-only');
  }
  if (node.hasConst) _refuseFixedValue(operation.path);
  if (parent.children != null &&
      parent.children!.containsKey(token) &&
      parent.additionalChildren == null) {
    throw AisetFailure(
        AisetErrorCode.forbidden, 'Path \'${operation.path}\' is a fixed declared child');
  }
  if (node.secret && !principal.has(AisetPermission.editSecret)) {
    throw AisetFailure(AisetErrorCode.secretAccessDenied,
        'Path \'${operation.path}\' is a secret subtree');
  }
  if (newKey == null || newKey.isEmpty) {
    throw AisetVeto('rename requires a non-empty "to" key');
  }
  if (newKey != token && !(parent.children?.containsKey(newKey) ?? false)) {
    _authorizeNewKey(parent, newKey, parentPointer, principal);
  }
  // The D4 marker question comes LAST: the protections above and the
  // governance of `_authorizeNewKey` answer WHO may rename, and only
  // then is the submitted NAME asked whether it is persistable, so a hostile
  // key name never downgrades a `FORBIDDEN`/`SECRET_ACCESS_DENIED` into an
  // `operation` issue. It is asked here rather than inside
  // `_authorizeNewKey` because that gate is skipped when the parent DECLARES
  // the target key, and a rename into a declared key still creates that name
  // in the document. A rename that keeps the name creates no key.
  if (newKey != token) _refuseRedactionMarker(newKey, parentPointer);
  // The renamed key must not collide, and the value it carries keeps
  // its own source bytes; `applyRename` refuses a duplicate.
  final renamed = _splice(document, () => document.applyRename(operation.path, newKey));
  // The renamed key is a value the batch created at its new
  // pointer, so the protections of that position apply to it.
  _authorizeCreatedValue(descriptor, '$parentPointer/${escapeToken(newKey)}', principal);
  return renamed;
}

/// Runs one splice and turns its failures into the pipeline's own refusal
/// shapes.
String _splice(Json5Document document, String Function() edit) {
  try {
    return edit();
  } on Json5CommentConflictException catch (error) {
    throw AisetVeto(error.message, preservationConflict: true);
  } on Json5SourceException catch (error) {
    throw AisetVeto(error.message);
  }
}

String _requireValueText(AisetOperation operation) {
  final valueText = operation.valueText;
  if (valueText == null || valueText.trim().isEmpty) {
    throw AisetVeto('value_text is required');
  }
  return valueText;
}

/// The redaction sentinel the sensitive-source rule refuses in a key position
/// (`spec_aiset_extensions.md` D4: "Writes reject `REDACTED` in key fields").
///
/// This library never PRODUCES the marker: it refuses an
/// inaccessible raw source instead of emitting a redacted copy
/// (`AisetSnapshot.sourceText` answers `SECRET_ACCESS_DENIED`), so no read,
/// view or export path carries it and the name is private here
/// on purpose. It exists for one direction only — rejecting input that
/// came from a host's own redacted representation (the reference's
/// `hosted.py` `_contains_marker`/`_redact_keys`), which would otherwise be
/// persisted as real data.
const String _redactionMarker = 'REDACTED';

/// Refuses a key that [keyName] creates when that name is the redaction
/// marker.
///
/// A hostile caller or a buggy UI can copy a redacted representation and submit
/// it as genuine input, storing the literal sentinel at a key position. That
/// leaks nothing (the text is already a placeholder) but it silently corrupts
/// the document with a marker that looks like data, so the write gate
/// answers it as a problem with the operation: an
/// [AisetVeto], reported as the batch's one `operation` issue
/// (`SPEC.md` amendment 8).
///
/// The question is the KEY NAME and nothing else: no submitted value is
/// scanned, the comparison is the exact marker spelled case-sensitively
/// (no other variant is reserved), and a key that is only being
/// overwritten is not refused — changing a value is not creating a marker.
/// The message names the position and never a value (SEC-01).
///
/// Why no template-fallback branch is needed: an
/// object key in this grammar is either an unquoted identifier run or
/// a quoted string, and [keyName] is always the decoded
/// label — a `String`, never a `TemplateRef`. A
/// bare `${VAR}` token is not accepted in key position at all
/// (the parser refuses it), and a quoted key that spells a placeholder keeps
/// it as literal key text, so the `${VAR:-REDACTED}`
/// form is a different name rather than a marker with a hidden default. The
/// resolver's `:-` fallback answers a VALUE and can never name a key.
/// Both halves are pinned in `redaction_marker_p3_test.dart`.
///
/// The reference asks a DIFFERENT position, and the difference is
/// registered rather than hidden: `hosted.py` `_finish_write` re-reads
/// the written candidate and refuses, with `Forbidden`, the sentinel
/// anywhere in the VALUES under the host's registered server-key paths
/// (`_contains_marker` recurses over dict values, list items,
/// `TemplateRef.default` and marker-equal strings; it never reads a key
/// NAME). This product has no host layer, no registered key paths and no
/// redacted view to re-read — the excluded P4/P5 model — so the
/// core answers the one position it does own: the NAME of a key
/// an operation creates, per the frozen P3 design. The reference's
/// rights-denial code is likewise not copied: an impossible
/// NAME is a problem with the operation, while a secret
/// path the caller may not write stays `SECRET_ACCESS_DENIED` above.
void _refuseRedactionMarker(String keyName, String parentPointer) {
  if (keyName != _redactionMarker) return;
  // The position is spelled out in full: for a key nested
  // inside a submitted container the parent alone would not say
  // which name was refused.
  throw AisetVeto('\'$_redactionMarker\' is reserved for a redacted representation and '
      'cannot be a real key (D4) at \'$parentPointer/$_redactionMarker\'');
}

/// The node governing a dynamic key, when the parent declares one and the
/// key's governance admits it.
DescriptorNode? _dynamicKeyNode(
    CompiledDescriptor descriptor, String parentPointer, String token) {
  final parent = _parentNode(descriptor, parentPointer);
  if (parent == null) return null;
  if (parent.type == 'array') return null;
  if (parent.additionalChildren == null || !_governsKey(parent, token)) return null;
  return parent.additionalChildren;
}

/// The node governing an array item position.
DescriptorNode? _arrayItemGovernor(
    CompiledDescriptor descriptor, String parentPointer, String token) {
  final parent = _parentNode(descriptor, parentPointer);
  if (parent == null) return null;
  return _arrayItemFallback(parent, token);
}

/// The rules for `set`: one protection walk over the addressed node and over
/// every node inside the submitted value.
///
/// * The addressed position is either declared by the descriptor, a dynamic
///   key its `additional_children` governs, or an array item the array's
///   item node governs. Anything else is refused here rather than reported as
///   an `undeclared_path` by the validation stage: a write must never
///   introduce a key the descriptor does not govern
///   (`SPEC.md` amendment 8).
/// * A `secret` node may not be written without the secret edit
///   permission, and neither may a secret descendant of the submitted value.
/// * A `read_only` node may not be rewritten. A re-submission that spells
///   the stored text byte for byte is refused too: `read_only` says this
///   value is not this caller's to change, not that the change has to be
///   visible — the answer the executed baseline gives for its single-pointer
///   write, and the batch path gets the same rule here so that a staged
///   edit cannot bypass a protection the direct write enforces
///   (`SPEC_.md` 38; see the pipeline corpus).
/// * A `const` node may not be CHANGED. Unlike `read_only`
///   above, a re-submission that spells the fixed value again
///   is NOT a change and stores: `const` pins the value, not the
///   caller's right to re-send it. "Spells it again" is the
///   reference's own test — the value node's SOURCE BYTES — so
///   `'nope'`, `1.0` or `1e0` where the document carries `"nope"`
///   and `1` IS a change, while whitespace around the node is trivia
///   outside it (user ruling of 2026-12-15; see
///   [_changesFixedValue]). Text that does not parse changes nothing
///   and is NOT this gate's question: the splice refuses it, so the gate
///   stays silent rather than answering one input twice.
///   Creating a value at an absent `const` node stays the refusal this
///   function already gave and the `PENDING-A52` group now pins
///   (`SPEC_.md` D-5 scopes its `edit: true` relaxation to `read_only`
///   alone). The reference lets a matching creation through and answers a
///   mismatching one with the validator's `const` issue: that
///   difference is registered as `SPEC_.md` PENDING-A52, which KEEPS this
///   refusal; it sits outside C7f, no corpus case reaches this
///   pointer, and the behavior is pinned by the `PENDING-A52` group of
///   `test/functional/adopted_engine_semantics_test.dart`, not by the corpus.
///   A `const` DESCENDANT of a container write is refused the same way,
///   but only when the document already carried it — a creation there is
///   left to the validator's `const` issue, matching the
///   reference's candidate gate (`SPEC.md` §12; `SPEC_.md`
///   "Compatibility sync with aiset 0.1.1: adopted engine semantics",
///   cluster C7f).
/// * A `read_only`/`const` descendant may not change; see
///   [_authorizeSubmittedSubtree]. `const` reads the
///   document as it stands at THIS operation, so a fixed value an
///   earlier operation of the same batch created is already protected.
void _authorizeWrite(
  Json5Document document,
  CompiledDescriptor descriptor,
  String pointer,
  String valueText,
  Principal principal,
) {
  if (pointer.isEmpty) throw AisetVeto('The root pointer is read-only in v1');
  final (:parentPointer, :token) = splitPointer(pointer);
  final node = descriptor.nodeAt(pointer) ??
      _dynamicKeyNode(descriptor, parentPointer, token) ??
      _arrayItemGovernor(descriptor, parentPointer, token);
  if (node == null) {
    throw AisetVeto('Path \'$pointer\' is not declared by the descriptor');
  }
  if (node.secret && !principal.has(AisetPermission.editSecret)) {
    throw AisetFailure(
        AisetErrorCode.secretAccessDenied, 'Path \'$pointer\' is a secret subtree');
  }
  if (node.readOnly && addressesNode(document, pointer)) {
    throw AisetFailure(AisetErrorCode.forbidden, 'Path \'$pointer\' is read-only');
  }
  if (node.hasConst && !addressesNode(document, pointer)) {
    _refuseFixedValue(pointer);
  }
  // A `set` that WOULD CHANGE a fixed value already present at the
  // addressed pointer is refused the same way, with the same code:
  // `SPEC.md` §12 checks `const` as a boundary of the write, and
  // `SPEC_.md` "Compatibility sync with aiset 0.1.1: adopted engine
  // semantics" (handoff cluster C7f) ratifies `FORBIDDEN` over the retired
  // `VALIDATION_ERROR`-by-the-`const`-issue reading. The reference
  // candidate gate is the authority for the condition
  // (`service.py` `_authorize_source_candidate`: `if node.const is not
  // None and old is not None`, reached only for a CHANGED path), so a
  // re-submission that spells the fixed value again stores,
  // exactly as it does there.
  if (node.hasConst && _changesFixedValue(document, pointer, valueText) == true) {
    _refuseFixedValue(pointer);
  }
  // The D4 marker question is the LAST thing `set` asks: the protections
  // above and the descendant walk answer the caller's rights over this
  // position and over the value, and only then is a submitted NAME asked
  // whether it is persistable, so a hostile key never downgrades a
  // `FORBIDDEN`/`SECRET_ACCESS_DENIED` into an `operation` issue.
  //
  // Only a key this write CREATES is asked: a `set` that
  // overwrites a name the object already holds changes a value and
  // creates no marker (D4).
  _authorizeSubmittedSubtree(document, descriptor, pointer, valueText, principal);
  _refuseCreatedMarkerKeys(document, pointer, valueText);
}

/// The source position an `add` writes its value to.
///
/// A named `add` creates its own key, so the value lands at the
/// addressed pointer; the append token selects the position past the
/// array's last item, which is where a key inside an
/// appended object would be created. A container that is absent
/// or not an array answers index 0: `_authorizeAdd` has already refused
/// such an `add` before this is ever asked, so the value is unreachable
/// rather than a guess.
String _addedPosition(Json5Document document, String pointer) {
  if (!pointer.endsWith('/$appendMarker')) return pointer;
  final container = pointer.substring(0, pointer.length - '/$appendMarker'.length);
  final items = nodeAt(document, container);
  final index = items is ArrayNode ? items.items.length : 0;
  return '$container/$index';
}

/// Refuses every key named by the redaction marker that writing
/// [valueText] at [pointer] would CREATE.
///
/// The walk is the one the descendant gate above already makes
/// ([submittedPaths]), so `set`-ing a whole container cannot smuggle the
/// sentinel in one level down, where the addressed pointer alone shows
/// nothing. The existence question is asked of [document] — the source
/// as it stands at THIS operation, which is what `SPEC.md` §12
/// requires — so a name the document does not hold yet is a
/// creation, while a marker name the replaced position already carried
/// is only being overwritten.
///
/// Silence is deliberate for a submission the splice itself refuses
/// (unparseable text): the pipeline reports that refusal as its own
/// answer, exactly as [_authorizeSubmittedSubtree] and
/// [_changesFixedValue] stay quiet for the same reason.
void _refuseCreatedMarkerKeys(Json5Document document, String pointer, String valueText) {
  final Object? submitted;
  try {
    submitted = Json5Document(valueText, origin: '<value_text>').storedValue();
  } on Json5SourceException {
    return;
  }
  for (final path in submittedPaths(pointer, submitted)) {
    final (:parentPointer, :token) = splitPointer(path);
    if (token != _redactionMarker) continue;
    // An absent container counts as not holding the name, because
    // this write is what brings the name in.
    final parent = nodeAt(document, parentPointer);
    if (parent is ObjectNode && parent.member(token) != null) continue;
    _refuseRedactionMarker(token, parentPointer);
  }
}

/// The refusal every `const` gate answers with.
///
/// One message at the six sites that guard a fixed value (rename, an
/// absent node, a changed value at the addressed pointer, a changed
/// descendant, a removal, a reordered container), because
/// `SPEC.md` §12 treats all of them as the same boundary: a fixed value is
/// not this caller's to move. The text names the pointer and never the
/// submitted value (SEC-01).
Never _refuseFixedValue(String path) => throw AisetFailure(
    AisetErrorCode.forbidden, 'Path \'$path\' has a fixed value');

/// Whether setting [valueText] at [pointer] would CHANGE the fixed value
/// [document] carries there.
///
/// The question is the reference's own, asked the reference's own way: it
/// splices the candidate first and only then authorizes the
/// BEFORE/AFTER pair (`_apply_to_candidate` plus
/// `_candidate_changed_paths`, which compares `source_of(node)`
/// on each side). So this builds the candidate the splice would produce
/// and asks the descendant question at the addressed
/// pointer. A re-spelling that preserves the decoded value IS
/// therefore a change (`'nope'` against `"nope"`, `1.0` or `1e0` against `1`,
/// `1` against `true`), while whitespace or a comment around the
/// node stays trivia outside it and stores. User ruling
/// of 2026-12-15 for cluster C7f.
///
/// `null` means the question does not arise: a submission the
/// splice refuses on its own terms (unparseable text, a pointer through
/// a scalar, a comment conflict) changes no value, and the pipeline reports
/// that refusal as its own answer; the gate stays silent
/// instead of answering one input twice.
bool? _changesFixedValue(
    Json5Document document, String pointer, String valueText) {
  final Json5Document candidate;
  try {
    candidate =
        Json5Document(document.applySet(pointer, valueText), origin: document.origin);
  } on Json5SourceException {
    return null;
  }
  return _fixedValueRespelled(document, candidate, pointer);
}

/// Whether the fixed value [before] carries at [path] is spelled
/// differently in [after].
///
/// `false` for a position [before] does not carry: creating a fixed value is
/// the validator's `const` question, exactly as the reference leaves it
/// (`if node.const is not None and old is not None`).
bool _fixedValueRespelled(
    Json5Document before, Json5Document after, String path) {
  final old = nodeAt(before, path);
  if (old == null) return false;
  final next = nodeAt(after, path);
  if (next == null) return true;
  return before.sliceOf(old) != after.sliceOf(next);
}

/// A `set` of a whole container must not slip a change past the protections
/// of a descendant (`SPEC.md` amendment 8).
///
/// [document] is the document AS IT STANDS at this operation
/// rather than the batch-start snapshot: `SPEC.md` §12 checks the
/// restrictions against the document as it stands at that point in the
/// batch, so a protected value an earlier operation of the same
/// batch created is already there to protect. The reference threads its
/// running text the same way (`service.py` `_apply_to_candidate`
/// rebuilds `before` for every operation).
///
/// Every path inside the submitted value is looked up in the
/// descriptor and, when the write actually changes what is stored
/// there, is subject to its `secret`/`read_only`/`const` protection: a
/// `secret` descendant requires the secret edit permission, while a
/// `read_only` and a `const` descendant are refused outright. Leaving a protected
/// subtree unchanged is not a modification of it, which is what lets a host
/// replace a whole object that happens to contain an untouched read-only,
/// fixed or secret field (the executed baseline's own `_check_editable` rule, and
/// `SPEC.md` amendment 8: the restriction "carries over" to a write only where
/// that write would change the protected value).
///
/// The two protections ask different questions, deliberately and in
/// exactly one place each:
///
/// * `secret`/`read_only` compare the DECODED
///   value (`sameTreeValue`). That value basis is a registered
///   divergence, `SPEC_.md` PENDING-A53, kept deliberately: the
///   reference compares the value node's source BYTES at this
///   gate too and refuses an unchanged-value re-spelling, which
///   would narrow acceptance for hosts that re-serialize quoting or number
///   spelling. It is NOT a consequence of D-5 (which scopes
///   `read_only` CREATABILITY, an absent node) nor of D-6 (C7a comment
///   ownership on structural edits). Attribution of the pins
///   around this exemption, measured rather than assumed: only
///   the merge "relaxation stays LOCAL" spelling case
///   (`merge_scalar_conflict_test.dart`: a `read_only` `1` re-submitted
///   as `1.0` stores, as `2` is refused) separates the value basis from a
///   byte test. The untouched-descendant cases
///   (`op_set_container_untouched_readonly_child`,
///   `rej_secret_descendant_unchanged_write_without_permission`) submit a
///   BYTE-IDENTICAL child, so they store under either reading and pin the
///   exemption's EXISTENCE, not its basis; the A38 rejections with a
///   genuinely changed child (`rej_readonly_descendant_write`,
///   `rej_secret_descendant_write_without_permission`) are refused under
///   either reading; and `rej_readonly_identical_rewrite` is the
///   DIRECT-pointer `read_only` rung and never reaches this branch.
/// * `const` compares the value node's SOURCE BYTES
///   (`_fixedValueRespelled`), which is the reference's own test and the user
///   ruling of 2026-12-15. A re-spelled fixed value is refused here even
///   though it decodes to the same value, while trivia around the node
///   stays trivia.
///
/// A changed `const` descendant is refused with `FORBIDDEN`, exactly as the
/// reference's candidate gate does it, rather than surfacing later as the
/// validator's `const` issue under `VALIDATION_ERROR`
/// (`SPEC_.md` "Compatibility sync with aiset 0.1.1: adopted engine
/// semantics", cluster C7f).
void _authorizeSubmittedSubtree(
  Json5Document document,
  CompiledDescriptor descriptor,
  String pointer,
  String valueText,
  Principal principal,
) {
  final Object? submitted;
  try {
    submitted = Json5Document(valueText, origin: '<value_text>').storedValue();
  } on Json5SourceException {
    // An unparseable submission is refused by the splice with
    // `PARSE_ERROR`; authorization does not invent a different answer for
    // the same text.
    return;
  }
  if (!isObjectValue(submitted) && submitted is! List) return;
  final Json5Document candidate;
  try {
    candidate =
        Json5Document(document.applySet(pointer, valueText), origin: document.origin);
  } on Object {
    // The splice is refused on its own terms; there is no candidate
    // to compare descendants against.
    return;
  }
  final before = document.storedValue();
  final after = candidate.storedValue();
  for (final path in submittedPaths(pointer, submitted)) {
    if (path == pointer) continue;
    final node = descriptor.nodeAt(path);
    if (node == null) continue;
    // A descendant the write leaves with the same value is not
    // modified, so no protection of it is engaged. This exemption is
    // VALUE-based for `secret` and `read_only` on purpose: the reference
    // compares BYTES here and refuses an unchanged-value re-spelling, and
    // keeping the value test is the registered divergence
    // `SPEC_.md` PENDING-A53 (NOT a consequence of D-5/D-6, and not a
    // consequence of the user's 2026-12-15 byte ruling, which was
    // scoped to `const`). The spelling case in the merge
    // "relaxation stays LOCAL" group is the pin that actually
    // separates the two readings; `const` asks its own,
    // stricter question below.
    if (!sameTreeValue(lookupStored(before, path), lookupStored(after, path))) {
      if (node.secret && !principal.has(AisetPermission.editSecret)) {
        throw AisetFailure(
            AisetErrorCode.secretAccessDenied, 'Path \'$path\' is a secret subtree');
      }
      if (node.readOnly) {
        throw AisetFailure(AisetErrorCode.forbidden, 'Path \'$path\' is read-only');
      }
    }
    // A `const` descendant the write CHANGES is the same class of
    // protection bypass as a `read_only` one, so it is refused here with
    // `FORBIDDEN` (`SPEC.md` §12 lists `const` beside `read_only` and `secret`
    // among the checked boundaries). Before this rule a fixed value could
    // only be caught downstream by the validator's `const`
    // issue, which the pipeline reports as `VALIDATION_ERROR` — the retired
    // reading; `SPEC_.md` "Compatibility sync with aiset 0.1.1: adopted engine
    // semantics" and the handoff cluster C7f ratify the reclassification
    // to `FORBIDDEN`, which is also what the reference's own
    // candidate gate does (`service.py` `_authorize_source_candidate`:
    // `if node.const is not None and old is not None: raise Forbidden`).
    // Two conditions come out of the same reference rule.
    // CHANGED means the fixed value's SOURCE BYTES differ
    // (`_fixedValueRespelled`, i.e. the reference's
    // `_candidate_changed_paths` + `source_of`), so a re-spelling that
    // preserves the decoded value is refused while padding around the node is
    // trivia. And `document`, not the batch-start
    // snapshot, is the side the guard reads
    // (`SPEC.md` §12: restrictions are checked against the document as it
    // stands at that point in the batch; the reference rebuilds `before`
    // per operation), so a fixed value an earlier operation of this
    // same batch created is ALREADY a protection to preserve — while a
    // descendant this write is the first to create stays the
    // validator's `const` question, exactly as the reference leaves it.
    if (node.hasConst && _fixedValueRespelled(document, candidate, path)) {
      _refuseFixedValue(path);
    }
  }
}

/// The rules for `add`: appending one array item or creating one object
/// key.
void _authorizeAdd(
  Json5Document document,
  CompiledDescriptor descriptor,
  String pointer,
  Principal principal,
) {
  final appended = pointer.endsWith('/$appendMarker');
  final containerPointer =
      appended ? pointer.substring(0, pointer.length - '/-'.length) : parentPointerText(pointer);
  final container = _nodeAtOrThrow(descriptor, containerPointer);
  if (appended) {
    if (!addressesNode(document, containerPointer)) {
      throw AisetVeto('Missing object key \'${splitPointer(containerPointer).token}\'');
    }
    if (container.type != 'array') {
      throw AisetVeto('The append token \'-\' requires an array at \'$containerPointer\'');
    }
    _authorizeCreatedValueAt(container, containerPointer, principal);
    return;
  }
  if (container.type == 'array') {
    throw AisetVeto('Path \'$pointer\' addresses an array; '
        'use the \'-\' append token to add an item');
  }
  if (container.type != 'object') {
    throw AisetVeto('Cannot add to ${container.type} at \'$containerPointer\'');
  }
  final key = unescapePointerToken(pointer.substring(containerPointer.length + 1));
  _authorizeNewKey(container, key, containerPointer, principal);
  // The D4 marker question is asked LAST, after the governance vetoes and
  // `_authorizeNewKey` have answered whether this caller may put a key at
  // this position at all, so a hostile name never downgrades a
  // `FORBIDDEN`/`SECRET_ACCESS_DENIED` into an `operation` issue. Under an
  // open `additional_children` parent that creation gate admits any name,
  // and here the marker is the only thing that refuses it. The getTree
  // capability probe routes through this same `_authorizeAdd`, so a
  // reported `add_child` answer cannot drift from the operation's. An `add`
  // naming a key the object already holds is refused by the splice as a
  // duplicate; because this question is asked BEFORE the
  // splice, an `add` of the marker reports the reserved-name reason even
  // where that name is already stored — both refusals keep the batch
  // unwritten, and the message names the position, never a value
  // (SEC-01).
  _refuseRedactionMarker(key, containerPointer);
}

/// The rules for a key an operation creates.
void _authorizeNewKey(
  DescriptorNode parent,
  String key,
  String parentPointer,
  Principal principal,
) {
  final declared = parent.children?[key];
  if (declared == null && parent.additionalChildren == null) {
    throw AisetVeto('Key \'$key\' is not permitted at \'$parentPointer\'');
  }
  if (declared == null) {
    final allowed = parent.keyEnum;
    if (allowed != null && allowed.isNotEmpty && !allowed.contains(key)) {
      throw AisetVeto('Key \'$key\' is not in key_enum');
    }
    final pattern = parent.keyPattern;
    if (pattern != null && pattern.isNotEmpty && !keyMatchesPattern(pattern, key)) {
      throw AisetVeto('Key \'$key\' does not match key_pattern');
    }
  }
  _authorizeCreatedValueAt(declared ?? parent.additionalChildren!, parentPointer, principal);
}

/// The protections a newly created value is subject to.
///
/// A `read_only` or `secret` declaration governs the value, so
/// creating one requires the same permission editing one
/// would. The executed baseline checks neither for `add`, which
/// lets a principal without the secret permission create a
/// value under a secret-governed node; this product requires it
/// (`SPEC.md` amendments 8, 9 and 26, SEC-01).
void _authorizeCreatedValueAt(DescriptorNode child, String parentPointer, Principal principal) {
  if (child.readOnly) {
    throw AisetFailure(AisetErrorCode.forbidden,
        'Path \'$parentPointer\' declares read-only children');
  }
  if (subtreeHasSecret(child) && !principal.has(AisetPermission.editSecret)) {
    throw AisetFailure(AisetErrorCode.secretAccessDenied,
        'Path \'$parentPointer\' is a secret subtree');
  }
}

/// The protections of the value a batch just created at [newPointer].
void _authorizeCreatedValue(
    CompiledDescriptor descriptor, String newPointer, Principal principal) {
  final node = descriptor.nodeAt(newPointer);
  if (node == null) return;
  _authorizeCreatedValueAt(node, parentPointerText(newPointer), principal);
}

/// The permissions that block removing [node].
void _authorizeRemoval(
  DescriptorNode node,
  DescriptorNode? parent,
  String pointer, {
  required String token,
  required Principal principal,
}) {
  if (node.required) {
    throw AisetFailure(AisetErrorCode.forbidden,
        'Path \'$pointer\' is required and cannot be removed');
  }
  if (node.readOnly) {
    throw AisetFailure(AisetErrorCode.forbidden, 'Path \'$pointer\' is read-only');
  }
  if (node.hasConst) _refuseFixedValue(pointer);
  final fixedDeclaredChild = parent != null &&
      parent.type == 'object' &&
      (parent.children?.containsKey(token) ?? false) &&
      parent.additionalChildren == null;
  if (fixedDeclaredChild) {
    throw AisetFailure(
        AisetErrorCode.forbidden, 'Path \'$pointer\' is a fixed declared child');
  }
  if (node.secret && !principal.has(AisetPermission.editSecret)) {
    throw AisetFailure(
        AisetErrorCode.secretAccessDenied, 'Path \'$pointer\' is a secret subtree');
  }
}

/// The rules for `drop`, the doctor's operation on a key the descriptor
/// does not declare.
///
/// A declared path is refused: `drop` never replaces `remove`.
/// Inside a union no alternative declares the key, so removing it cannot make
/// the value match any alternative worse; a read-only shape or a secret
/// subtree still blocks it. Admissibility considers
/// every alternative, as the amendment requires.
void _authorizeDrop(
  CompiledDescriptor descriptor,
  Json5Document document,
  String pointer,
  Principal principal,
) {
  if (pointer.isEmpty) throw AisetVeto('The root pointer cannot be dropped');
  final (:parentPointer, :token) = splitPointer(pointer);
  if (descriptor.nodeAt(pointer) != null) {
    throw AisetVeto('Path \'$pointer\' is declared; use remove, not drop');
  }
  final parent = _nodeAtOrThrow(descriptor, parentPointer);
  if (parent.type == 'union') {
    final options = parent.optionNodes ?? const <DescriptorNode>[];
    if (options.any((option) => option.readOnly || option.hasConst)) {
      throw AisetFailure(AisetErrorCode.forbidden,
          'Path \'$parentPointer\' contains a read-only shape');
    }
    if (subtreeHasSecret(parent) && !principal.has(AisetPermission.editSecret)) {
      throw AisetFailure(
          AisetErrorCode.secretAccessDenied, 'Path \'$parentPointer\' is a secret subtree');
    }
    if (!addressesNode(document, pointer)) {
      throw AisetVeto('Missing object key \'$token\'');
    }
    return;
  }
  if (parent.type != 'object') {
    throw AisetVeto('Cannot drop a key from ${parent.type} at \'$pointer\'');
  }
  if (parent.readOnly) {
    throw AisetFailure(
        AisetErrorCode.forbidden, 'Path \'$parentPointer\' is read-only');
  }
  if (subtreeHasSecret(parent) && !principal.has(AisetPermission.editSecret)) {
    throw AisetFailure(
        AisetErrorCode.secretAccessDenied, 'Path \'$parentPointer\' is a secret subtree');
  }
  if (!addressesNode(document, pointer)) {
    throw AisetVeto('Missing object key \'$token\'');
  }
}

/// The rules for `move`: only array items move, and only into an array index.
///
/// A move reorders the container and carries the item's comments with
/// it. The item's own `read_only` and `const` flags do not block a
/// reorder of the container they sit in, because the value keeps its
/// source bytes; a `read_only` or `const` **array** may not be
/// reordered at all, and a secret item may only be moved by a principal
/// that may edit that subtree.
void _authorizeMove(
  CompiledDescriptor descriptor,
  Json5Document document,
  AisetOperation operation,
  Principal principal,
) {
  final source = operation.from;
  if (source == null || source.isEmpty) throw AisetVeto('move requires a "from" pointer');
  if (!addressesNode(document, source)) {
    throw AisetVeto('Path \'$source\' does not exist');
  }
  final (:parentPointer, :token) = splitPointer(source);
  final parent = _nodeAtOrThrow(descriptor, parentPointer);
  if (parent.type != 'array') throw AisetVeto('Only array items can be moved');
  final target = _nodeAtOrThrow(descriptor, splitPointer(operation.path).parentPointer);
  if (target.type != 'array') throw AisetVeto('A move target must be an array index');
  if (parent.readOnly) {
    throw AisetFailure(
        AisetErrorCode.forbidden, 'Path \'$parentPointer\' is read-only');
  }
  if (parent.hasConst) _refuseFixedValue(parentPointer);
  final item = descriptor.nodeAt(source) ?? _arrayItemFallback(parent, token);
  if (item == null) {
    throw AisetVeto('Path \'$source\' is not declared by the descriptor');
  }
  if (item.secret && !principal.has(AisetPermission.editSecret)) {
    throw AisetFailure(
        AisetErrorCode.secretAccessDenied, 'Path \'$source\' is a secret subtree');
  }
}

/// The node the descriptor governs at [pointer]: the declared node, an
/// admitted dynamic key, or the governing array item.
DescriptorNode _governedNode(
  CompiledDescriptor descriptor,
  String pointer, {
  required String parentPointer,
  required String token,
}) {
  final node = descriptor.nodeAt(pointer) ??
      _dynamicKeyNode(descriptor, parentPointer, token) ??
      _arrayItemGovernor(descriptor, parentPointer, token);
  if (node == null) {
    throw AisetVeto('Path \'$pointer\' is not declared by the descriptor');
  }
  return node;
}

/// The node governing the array item at [token]: the declared item node, or
/// the last declared alternative for an index past them.
DescriptorNode? _arrayItemFallback(DescriptorNode parent, String token) {
  if (parent.type != 'array' || !isIndexToken(token)) return null;
  return parent.itemNode ??
      (parent.optionNodes == null || parent.optionNodes!.isEmpty
          ? null
          : parent.optionNodes!.last);
}

/// The node the descriptor declares at [pointer].
DescriptorNode _nodeAtOrThrow(CompiledDescriptor descriptor, String pointer) {
  if (pointer.isEmpty) return descriptor.root;
  final node = descriptor.nodeAt(pointer);
  if (node == null) {
    throw AisetVeto('Path \'$pointer\' is not declared by the descriptor');
  }
  return node;
}

/// The declared node of [parentPointer], or `null` when the descriptor says
/// nothing there.
DescriptorNode? _parentNode(CompiledDescriptor descriptor, String parentPointer) =>
    parentPointer.isEmpty ? descriptor.root : descriptor.nodeAt(parentPointer);

/// Whether an object governs undeclared [key] through its dynamic children.
///
/// One predicate answers the governance question everywhere in this product —
/// the validator, the descriptor node lookup, the resolver and this
/// write gate all route through [governsKey], the
/// dialect-check-then-full-match entry point (`SPEC.md` §5,
/// `SPEC_.md` "Compatibility sync with aiset 0.1.1: adopted engine
/// semantics", decision D-1; the baseline's retired
/// `d4adb45` split of `re.search` against a prefix match, report A25,
/// is closed upstream and by that predicate).
bool _governsKey(DescriptorNode node, String key) {
  if (node.additionalChildren == null) return false;
  final allowed = node.keyEnum;
  if (allowed != null && allowed.isNotEmpty && !allowed.contains(key)) return false;
  final pattern = node.keyPattern;
  if (pattern != null && pattern.isNotEmpty && !keyMatchesPattern(pattern, key)) return false;
  return true;
}

/// Whether [pattern] admits [key]: the ONE governance entry point
/// [governsKey] — the accepted dialect of `docs/grammars.md` §1
/// checked once, then the full match. Kept as the pipeline's name
/// for the question (it is the host-facing export); it adds no
/// rule of its own.
bool keyMatchesPattern(String pattern, String key) => governsKey(pattern, key);

/// Whether the subtree under [node] declares a secret anywhere.
///
/// The question the write pipeline and the event filter both have to
/// answer: a read-only or secret descendant of the
/// position being written is protected even when the addressed node
/// itself is not (`SPEC.md` amendments 8, 9 and 26, SEC-01).
bool subtreeHasSecret(DescriptorNode? node) {
  if (node == null) return false;
  if (node.secret) return true;
  for (final child in (node.children ?? const <String, DescriptorNode>{}).values) {
    if (subtreeHasSecret(child)) return true;
  }
  if (subtreeHasSecret(node.additionalChildren)) return true;
  for (final option in node.optionNodes ?? const <DescriptorNode>[]) {
    if (subtreeHasSecret(option)) return true;
  }
  return subtreeHasSecret(node.itemNode);
}

/// The identity index of [document]: each entry node, value node
/// and the document itself mapped to the pointer that addresses it.
///
/// The CST records comment ownership by node identity, so turning
/// "which comments does this entry own" into "which comments
/// lie outside the paths this batch addressed" needs this map. It is
/// built by one walk and holds no state of its own.
Map<Object, String> pointerIndex(Json5Document document) {
  final out = <Object, String>{document: '', document.root: ''};
  void walk(ValueNode node, String pointer) {
    out[node] = pointer;
    if (node is ObjectNode) {
      for (final member in node.members) {
        final child = '$pointer/${escapeToken(member.label)}';
        out[member] = child;
        walk(member.value, child);
      }
    } else if (node is ArrayNode) {
      for (var index = 0; index < node.items.length; index++) {
        final item = node.items[index];
        final child = '$pointer/$index';
        out[item] = child;
        walk(item.value, child);
      }
    }
  }

  walk(document.root, '');
  return out;
}
