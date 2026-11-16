part of 'controller.dart';

// The value and result types of [AisetEditorController] commands
// (`SPEC.md` amendments 15 and 16, stage 3a).
//
// Nothing here performs I/O: every type is a plain immutable
// result handed out by a controller command. Lists and sets are copied
// into unmodifiable views at construction.

/// How an [AisetEditorController.applyPending] call ended.
///
/// The controller never invents its own success: the status is a
/// reading of the service's own [AisetWriteResult], and the full
/// result stays available on [AisetApplyOutcome.write].
enum AisetApplyStatus {
  /// The batch committed. [AisetWriteResult.applicationState] still
  /// distinguishes `applied` from `reload_required` / `restart_required`.
  applied,

  /// The batch committed but the host application handler failed:
  /// the file IS saved (`SPEC.md` amendment 8, APP-01).
  applyFailed,

  /// The commit outcome could not be established; the state was
  /// re-read instead of the write being repeated
  /// (`SPEC.md` amendment 8). The draft is preserved.
  uncertain,

  /// The document changed while the draft was prepared
  /// (`REVISION_CONFLICT`): the controller entered its conflict
  /// state, the source is untouched and the draft is preserved
  /// (`SPEC.md` amendment 8).
  conflict,

  /// Any other refusal: a permission denial, an invalid batch, a
  /// preservation conflict or a local caller error (empty draft).
  /// Nothing was written and the draft is preserved.
  refused,
}

/// The outcome of [AisetEditorController.applyPending].
final class AisetApplyOutcome {
  /// Builds an outcome. Only the controller constructs this.
  const AisetApplyOutcome._({
    required this.status,
    this.write,
    this.failure,
  });

  /// How the call ended.
  final AisetApplyStatus status;

  /// The service's own result, or `null` when the call never reached the
  /// pipeline (a local refusal such as an empty draft).
  final AisetWriteResult? write;

  /// The stable failure behind a refusal or a conflict; the same
  /// object [AisetWriteResult.failure] carries when a pipeline result
  /// exists.
  final AisetFailure? failure;
}

/// The answer of one [AisetEditorController.validatePending] call: the
/// dry run of the WHOLE staged batch through the service pipeline
/// (`SPEC.md` amendment 15 "Validate", HUI-09: the check is the
/// service's, never a controller re-implementation).
final class AisetPendingValidation {
  /// Builds a validation answer. Only the controller constructs this.
  const AisetPendingValidation._({
    required this.valid,
    required this.issues,
    required this.checkedAgainstRevision,
    required this.draftEpoch,
    this.candidateText,
    this.failure,
  });

  /// Whether the candidate the draft would produce is free of blocking
  /// issues. False for a refusal the dry run never got past
  /// (stale revision, denied permission).
  final bool valid;

  /// Every structured issue the validation stages found, in the
  /// service's own ordering.
  final List<AisetIssue> issues;

  /// The candidate source text the service projected for THIS principal
  /// (`SPEC.md` SEC-01: a principal that may not read a declared secret
  /// receives that subtree dropped from the reported text), or `null` when
  /// no candidate or projection exists.
  final String? candidateText;

  /// The refusal that stopped the dry run, if any.
  final AisetFailure? failure;

  /// The source revision the candidate was checked against.
  final String checkedAgainstRevision;

  /// The draft epoch this answer belongs to; see
  /// [AisetEditorController.validationIsCurrent].
  final int draftEpoch;
}

/// The controller's revision-conflict state (`SPEC.md` amendment 8:
/// "Automatically applying a stale draft over a fresh document is
/// forbidden. The UI keeps the draft and offers reread, diff, rebase
/// or cancel").
///
/// The controller sets it when an [AisetEditorController.applyPending]
/// answer comes back `REVISION_CONFLICT`, and clears it on a successful
/// [AisetEditorController.reload] or
/// [AisetEditorController.applyPending].
final class AisetConflictState {
  /// Builds a conflict state. Only the controller constructs this.
  const AisetConflictState._({
    required this.failure,
    required this.editorRevision,
    this.storedRevision,
  });

  /// The service's own failure, with the stable `REVISION_CONFLICT`
  /// code.
  final AisetFailure failure;

  /// The source revision the editor's draft was prepared against.
  final String editorRevision;

  /// The revision the service reports as current, parsed from the
  /// failure detail on a best-effort basis; `null` when the detail
  /// carried no token. A revision token is a hash, not a value, so
  /// reporting it is values-free (`SPEC.md` amendments 26 and 36).
  final String? storedRevision;
}

/// What a search term matched on (`SPEC_.md` amendment 42: search MUST
/// cover title, description, key/path and stored value).
enum AisetSearchField {
  /// The node's own key — the last pointer token.
  key,

  /// The node's full JSON Pointer path.
  path,

  /// The node's `title` in any of its forms of `SPEC_.md` 41/46.
  title,

  /// The node's `description` in any of its forms.
  description,

  /// The node's stored value text.
  value,
}

/// One search result row of [AisetEditorController.search].
///
/// A row carries only data this principal is already allowed to see:
/// paths and values are read off the authorized snapshot the service
/// projected, and titles and descriptions come from the descriptor, which
/// holds no configured values (`SPEC.md` SEC-01 at the controller surface).
final class AisetSearchHit {
  /// Builds a row. Only the controller constructs this.
  const AisetSearchHit._({
    required this.path,
    required this.key,
    required this.matchedOn,
    required this.secret,
    this.title,
    this.description,
    this.valueText,
  });

  /// The JSON Pointer of the matched node.
  final String path;

  /// The node's key — the unescaped last pointer token.
  final String key;

  /// The localized `title` resolved for the controller's locale, or `null`
  /// when the descriptor declares none.
  final String? title;

  /// The localized `description` resolved for the controller's locale, or
  /// `null` when the node has none.
  final String? description;

  /// The rendered stored value of a scalar node
  /// (`SPEC_.md` amendment 42 "stored value text"; placeholders appear as
  /// their `${VAR}` source token, which names a variable
  /// and never a resolved value). `null` for a container.
  final String? valueText;

  /// Which fields the query matched.
  final Set<AisetSearchField> matchedOn;

  /// Whether the node's descriptor entry is `secret: true` — for a
  /// principal without `settings_read_secret`, whether ANY secret
  /// governs the position on the prefix chain (the same
  /// walk `AisetService._authorized` applies).
  ///
  /// A value only ever reaches a row through the authorized
  /// projection, so a secret subtree this principal may not read has
  /// NO row at all; a row flagged secret for a reader that
  /// MAY see the value tells the widget layer to render
  /// `SPEC_.md` amendment 44's mask. A hidden subtree's POINTER is
  /// still disclosed by the service's own `secret_redacted`
  /// reports — the accepted T2C-SECR-02 distinction (a pointer is not
  /// a value) — and a search row never adds what those reports
  /// do not already make.
  final bool secret;
}

/// The answer of one [AisetEditorController.search] call.
final class AisetSearchResults {
  /// Builds a result set. Only the controller constructs this; the
  /// parameter is publicly named `hits`.
  const AisetSearchResults._({required this._hits, required this.query, required this.locale});

  final List<AisetSearchHit> _hits;

  /// The query as submitted.
  final String query;

  /// The locale the title and description tiers were resolved for, or
  /// `null` when the controller has none (the descriptor default language
  /// then answers, `SPEC_.md` amendment 41).
  final String? locale;

  /// The matching rows, in document order. Unmodifiable.
  List<AisetSearchHit> get hits => List<AisetSearchHit>.unmodifiable(_hits);
}

/// The stable reason vocabulary of a non-found [AisetRevealTarget]
/// (values-free, `SPEC.md` amendment 26).
abstract final class AisetRevealReason {
  /// The controller has no loaded snapshot yet.
  static const String noSnapshot = 'no-snapshot';

  /// The whole document is withheld from this principal (its root is an
  /// inaccessible secret); no position inside it resolves.
  static const String withheld = 'withheld';

  /// The path is a declared secret subtree this principal may not
  /// read: the path exists, the content does not.
  static const String redactedSecret = 'redacted-secret';

  /// The descriptor governs the path but the authorized view holds no
  /// value there.
  static const String absent = 'absent';

  /// The descriptor declares nothing at the path.
  static const String undeclared = 'undeclared';
}

/// Where [AisetEditorController.revealPath] says a pointer leads
/// (`SPEC.md` amendment 15: "errors with path and reveal/focus").
///
/// The target resolves against the controller's CURRENT authorized
/// snapshot and descriptor only — reveal is never a storage read; a path
/// that moved since the last load reports [AisetRevealTarget.found] false
/// rather than re-fetching.
final class AisetRevealTarget {
  /// Builds a target. Only the controller constructs this.
  const AisetRevealTarget._({
    required this.path,
    required this.found,
    required this.declared,
    required this.redacted,
    required this.snapshotRevision,
    this.identity,
    this.line,
    this.column,
    this.reason,
  });

  /// The pointer that was revealed.
  final String path;

  /// Whether the node exists in the current authorized view.
  final bool found;

  /// Whether the descriptor governs this path.
  final bool declared;

  /// Whether the path is a secret withheld from this principal — the
  /// honest "value hidden + reason" surface the stage-3 secret
  /// constraint demands below the widget level
  /// (`SPEC_.md` amendment 44).
  final bool redacted;

  /// The stable reason when [found] is false (see [AisetRevealReason]).
  final String? reason;

  /// The CST value node addressed in the snapshot's parsed document: a
  /// stable identity token WITHIN this snapshot instance for the widget
  /// layer to key a reveal/focus on. `null` when nothing resolves or
  /// the document source is not visible to this principal.
  final ValueNode? identity;

  /// The snapshot revision the target was resolved against; a
  /// widget compares it with the current one to drop a stale reveal.
  final String snapshotRevision;

  /// The 1-based source position of the node, when [found] AND the raw
  /// source is visible to this principal.
  final int? line, column;
}

/// The answer of one [AisetEditorController.reload] call.
final class AisetReloadResult {
  /// Builds a result. Only the controller constructs this.
  const AisetReloadResult._({this.snapshot, this.failure});

  /// The freshly reread, authorized snapshot, or `null` when the reload
  /// failed.
  final AisetSnapshot? snapshot;

  /// The stable failure when the source refused or broke (a refusal is
  /// never an absent document, `SPEC.md` amendments 11 and 26).
  final AisetFailure? failure;
}
