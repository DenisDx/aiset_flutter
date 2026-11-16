/// RETIRED `DECISION(interim-l10n)` chrome-string goldens
/// (stage-3 slice 3e-i): the production chrome strings moved to
/// the ARB resources (`lib/l10n/app_en.arb` +
/// generated `AppLocalizations`), and `lib/src/l10n_strings.dart`
/// is gone. This file keeps the SAME constant names and
/// values as the TEST-SIDE golden copy: the slice-3b/3c/3d widget
/// tests assert rendered text against these consts, and
/// `test/l10n_migration_test.dart` pins that every golden
/// equals the generated `AppLocalizations` getter, so a
/// changed resource fails the suite instead of silently
/// diverging from the assertions.
///
/// This is TEST code (`test/test_utils/`), not library code:
/// the `SPEC_.md` amendment 40 rule "no user-facing string
/// literal may live in LIBRARY code" is satisfied by the ARB
/// migration; the interim file it retired lived in
/// `lib/`, this one does not.
library;

/// The chrome strings of the default editor tree (see the library
/// doc for the DECISION(interim-l10n) rule).
abstract final class AisetEditorStrings {
  const AisetEditorStrings._();

  // -- leaf-state renderings (`SPEC.md` amendment 2's six
  //    distinct states; each is a DISTINCT text so the
  //    display never conflates two of them) --

  /// The rendering of a stored explicit `null`.
  static const String leafExplicitNull = 'explicit null';

  /// The rendering of a stored `false` (distinct from absence).
  static const String leafFalse = 'false';

  /// The rendering of a stored `true`.
  static const String leafTrue = 'true';

  /// The rendering of a stored zero — the bare digit keeps it
  /// distinct from an absent or a null row.
  static const String leafZero = '0';

  /// The rendering of a stored empty string: the quotes show it is
  /// `""`, not absence.
  static const String leafEmptyString = '""';

  /// The rendering of an absent declared key.
  static const String leafAbsent = 'absent';

  /// The suffix marking the effective value as a materialized
  /// descriptor default (the sixth state: default-applied).
  static const String indicatorDefaultApplied = 'default';

  // -- container and secret renderings --

  /// The value column of an object container.
  static const String shapeObject = '{…}';

  /// The value column of an array container.
  static const String shapeArray = '[…]';

  /// The fixed-length mask of a secret value
  /// (`SPEC_.md` amendment 44: NOT the value length, so the
  /// mask leaks nothing). A chrome constant by the
  /// DECISION(interim-l10n) rule; stage 3e migrates it.
  static const String hiddenSecretMask = '••••';

  // -- indicators (`SPEC.md` amendment 15's indicator set) --

  /// The marker of a required node.
  static const String indicatorRequired = 'required';

  /// The marker of a read-only node.
  static const String indicatorReadOnly = 'read-only';

  /// The marker of a `const` node.
  static const String indicatorConst = 'const';

  /// The marker of a `secret` node (`SPEC_.md` amendment 44:
  /// the label that replaces any value text while masked).
  static const String indicatorSecret = 'protected';

  /// The marker of a position the CURRENT snapshot reports an
  /// error issue for.
  static const String indicatorInvalid = 'invalid';

  /// The badge on a row with a staged (`set`) operation.
  static const String badgePending = 'pending';

  /// The reason a secret row shows no value for a reader without
  /// the secret-read permission (`SPEC_.md` amendment 44's
  /// minimal gate; stable text).
  static const String reasonSecretHidden = 'hidden: secret-read permission required';

  /// The reason a row offers no editor although nothing else
  /// marks it (no write permission for this principal).
  static const String reasonNotEditable = 'not editable';

  // -- editor affordances --

  /// The placeholder of the inline scalar editor.
  static const String editorHint = 'New value';

  /// The commit button of the inline scalar editor (it stages a
  /// draft operation; committing the batch is the staged-list
  /// slice's Apply button).
  static const String actionCommit = 'Stage';

  /// The cancel button of the inline scalar editor.
  static const String actionCancel = 'Cancel';

  /// The reveal affordance of a masked secret row (present
  /// only when the value is already in this principal's
  /// authorized snapshot — amendment 44's read gate).
  static const String actionReveal = 'reveal';

  /// The hide affordance that closes a revealed secret.
  static const String actionHide = 'hide';

  /// The label of the add affordance. Slice 3b rendered it DISABLED
  /// on an absent row as a placeholder; slice 3c turned it into the
  /// real add command (the constant name stays for the
  /// migrated ARB key).
  static const String actionAddDisabled = 'add';

  /// The label of the remove affordance on a row (stages a `remove`).
  static const String actionRemove = 'remove';

  /// The label of the rename affordance on an object-member row.
  static const String actionRename = 'rename';

  /// The label of the move-up affordance on an array-item row.
  static const String actionMoveUp = 'up';

  /// The label of the move-down affordance on an array-item row.
  static const String actionMoveDown = 'down';

  /// The key field label of the inline add form.
  static const String formKeyLabel = 'Key';

  /// The value field label of the inline add form.
  static const String formValueLabel = 'Value';

  /// The field label of the inline rename form.
  static const String formNewKeyLabel = 'New key';

  /// The hint of the add form's value field: the text is
  /// stored-source text, a `${VAR}` token included.
  static const String hintFormValue =
      r'Raw stored text (JSON5); ${VAR} tokens stay tokens';

  /// The hint of the add/rename form's key field.
  static const String hintFormKey = 'The new key exactly as it will be stored';

  // -- affordance hints (`SPEC_.md` amendment 40: every
  //    interactive control carries a hint) --

  /// The hint of the add-a-child affordance on a container row.
  static const String hintAddChild = 'Add an entry to this container (staged)';

  /// The hint of the create affordance on an absent declared row.
  static const String hintCreate = 'Create this entry (staged)';

  /// The hint of the remove affordance.
  static const String hintRemove = 'Remove this entry (staged)';

  /// The hint of the rename affordance.
  static const String hintRename = 'Rename this key (staged)';

  /// The hint of the move-up affordance.
  static const String hintMoveUp = 'Move this item one position up (staged)';

  /// The hint of the move-down affordance.
  static const String hintMoveDown = 'Move this item one position down (staged)';

  // -- the draft/apply toolbar (`SPEC.md` amendment 15) --

  /// The Validate button: dry-runs the draft through the service.
  static const String actionValidate = 'Validate';

  /// The Apply button: commits the whole draft as one batch.
  static const String actionApply = 'Apply';

  /// The Revert button: drops the whole draft.
  static const String actionRevert = 'Revert';

  /// The Reload button: rereads the document through the service.
  static const String actionReload = 'Reload';

  /// The hint of the Validate button.
  static const String hintValidate = 'Check the staged changes against the service';

  /// The hint of the Apply button.
  static const String hintApply = 'Apply all staged changes as one atomic batch';

  /// The hint of the Revert button.
  static const String hintRevert = 'Discard all staged changes';

  /// The hint of the Reload button.
  static const String hintReload = 'Reread the document from storage';

  /// The chip marking an unsaved draft in the toolbar.
  static const String toolbarDirty = 'unsaved changes';

  /// The hint of the dirty chip.
  static const String hintToolbarDirty = 'The draft holds changes not yet applied';

  /// The apply outcome class label: the batch committed
  /// (`AisetApplyStatus.applied`).
  static const String statusApplied = 'Applied';

  /// The apply outcome class label: stored but the host apply
  /// handler failed (`SPEC.md` amendment 8, `apply_failed`).
  static const String statusApplyFailed = 'Saved, apply failed';

  /// The apply outcome class label: the commit outcome could not be
  /// established and was re-read (`SPEC.md` amendment 8).
  static const String statusUncertain = 'Uncertain';

  /// The apply outcome class label: a revision conflict
  /// (`REVISION_CONFLICT`, `SPEC.md` amendment 8).
  static const String statusConflict = 'Conflict';

  /// The apply outcome class label: any other refusal.
  static const String statusRefused = 'Refused';

  /// The reload outcome label for a failed reread.
  static const String statusReloadFailed = 'Reload failed';

  // -- the pending-draft panel --

  /// The title of the staged-operation draft panel.
  static const String draftTitle = 'Pending changes';

  /// The hint of the draft panel collapse toggle.
  static const String hintDraftToggle = 'Show or hide the staged operations';

  /// The clear-all button of the draft panel.
  static const String draftClear = 'Clear all';

  /// The hint of the clear-all button.
  static const String hintDraftClear = 'Drop every staged operation';

  /// The per-row remove button of the draft panel.
  static const String draftRemove = 'remove';

  /// The hint of a draft row's remove button.
  static const String hintDraftRemove = 'Drop this staged operation from the draft';

  /// The operation-kind label of a staged `set`.
  static const String opSet = 'set';

  /// The operation-kind label of a staged `add`.
  static const String opAdd = 'add';

  /// The operation-kind label of a staged `remove`.
  static const String opRemove = 'remove';

  /// The operation-kind label of a staged `move`.
  static const String opMove = 'move';

  /// The operation-kind label of a staged `rename`.
  static const String opRename = 'rename';

  /// The operation-kind label of a staged `drop`.
  static const String opDrop = 'drop';

  // -- the revision-conflict banner (`SPEC.md` amendment 8) --

  /// The title of the persistent revision-conflict banner.
  static const String conflictTitle = 'The document changed elsewhere';

  /// The label of the stored (current) revision in the banner.
  static const String conflictStoredLabel = 'Stored revision';

  /// The label of the editor-side revision in the banner.
  static const String conflictEditorLabel = 'Editor revision';

  /// The banner's adopt action: reload the fresh source,
  /// keeping the draft.
  static const String actionAdopt = 'Reload';

  /// The hint of the banner's adopt action.
  static const String hintAdopt = 'Reread the document and keep the draft for a re-check';

  /// The banner's keep-staged action: dismiss the banner without
  /// dropping the draft and without any automatic retry.
  static const String actionKeepStaged = 'Keep draft';

  /// The hint of the keep-staged action.
  static const String hintKeepStaged = 'Dismiss this notice; the draft is kept and nothing retries';

  /// The label of the root row when the descriptor gives
  /// it no title.
  static const String labelRoot = 'configuration';

  /// The loading placeholder while the first snapshot load
  /// runs.
  static const String statusLoading = 'Loading settings…';

  /// The expand glyph of a collapsed container row.
  static const String glyphCollapsed = '+';

  /// The collapse glyph of an expanded container row.
  static const String glyphExpanded = '-';

  // -- type names of the type chip --

  /// The chip for a string leaf.
  static const String typeString = 'string';

  /// The chip for an int leaf.
  static const String typeInt = 'int';

  /// The chip for a number leaf.
  static const String typeNumber = 'number';

  /// The chip for a bool leaf.
  static const String typeBool = 'bool';

  /// The chip for a node that declares an enum.
  static const String typeEnum = 'enum';

  /// The chip for an environment-placeholder template leaf.
  static const String typeTemplate = 'template';

  /// The chip for an object container.
  static const String typeObject = 'object';

  /// The chip for an array container.
  static const String typeArray = 'array';

  /// The chip for a union node.
  static const String typeUnion = 'union';

  /// The chip for an `any` node.
  static const String typeAny = 'any';

  /// The chip for a node typed explicit-null.
  static const String typeNull = 'null';

  /// The fallback chip for a node with no governing declaration.
  static const String typeUnknown = 'undeclared';

  // -- search (`SPEC.md` amendment 15 "search", `SPEC_.md` 42;
  //    slice 3d) --

  /// The hint (accessible name and semantics label) of the search
  /// input. Amendment 40 forbids a visible placeholder as
  /// the only carrier of meaning, so the field carries no
  /// placeholder widget at all and this text is its name.
  static const String searchHint = 'Search settings';

  /// The label of the button that empties the search field.
  static const String actionSearchClear = 'Clear';

  /// The hint of the search clear button.
  static const String hintSearchClear = 'Empty the search field and hide the results';

  /// The title line of the search results panel, with the
  /// result count.
  static const String searchResultsTitle = 'Search results';

  /// The hint of the search-results panel collapse toggle.
  static const String hintSearchResultsToggle =
      'Show or hide the search results';

  /// The message shown when the query matches nothing.
  static const String searchNoResults = 'Nothing found';

  /// The hint of one search-result row: tapping it reveals the
  /// matching setting in the tree.
  static const String hintSearchResultReveal =
      'Show this setting in the tree below';

  /// The accessible label of one search-result row; the
  /// [path] and the row's own text carry the meaning.
  static const String hintSearchResultRow = 'Search result';

  // -- the matched-field chips (`SPEC_.md` amendment 42) --

  /// The chip naming a result matched on its key.
  static const String matchOnKey = 'key';

  /// The chip naming a result matched on its path.
  static const String matchOnPath = 'path';

  /// The chip naming a result matched on its title.
  static const String matchOnTitle = 'title';

  /// The chip naming a result matched on its description.
  static const String matchOnDescription = 'description';

  /// The chip naming a result matched on its stored value text.
  static const String matchOnValue = 'value';

  // -- reveal feedback (`SPEC.md` amendment 15 "reveal/focus") --

  /// The reveal feedback when the target row is not
  /// rendered at all (collapsed away or inside a hidden subtree);
  /// an ordinary reveal expands the ancestors so this
  /// normally cannot happen.
  static const String revealNotVisible = 'Not visible in the tree';

  /// The reveal feedback for a whole document withheld from this
  /// principal (`AisetRevealReason.withheld`); no position
  /// inside it resolves.
  static const String revealReasonWithheld =
      'The document is not readable for this principal';

  /// `AisetRevealReason.redactedSecret` answers with the existing
  /// [reasonSecretHidden]; the mapping lives in the reveal
  /// feedback of `editor_search.dart`.

  /// The reveal feedback for a declared position the current authorized
  /// view holds no value at (`AisetRevealReason.absent`).
  static const String revealReasonAbsent = 'Nothing is stored at this path yet';

  /// The reveal feedback for a path the descriptor governs nowhere
  /// (`AisetRevealReason.undeclared`).
  static const String revealReasonUndeclared =
      'This path is not declared by the descriptor';

  /// The reveal feedback when the controller has no snapshot loaded
  /// (`AisetRevealReason.noSnapshot`).
  static const String revealReasonNoSnapshot = 'No document is loaded yet';

  /// The fallback reveal message for an unmapped reason token:
  /// the stable reason itself is rendered with it, so the
  /// surface never stays silent and never guesses.
  static const String revealReasonUnknown = 'Reveal refused';

  // -- the diagnostics panel (`SPEC.md` amendment 15 "errors with path
  //    and reveal/focus", slice 3d) --

  /// The title of the diagnostics panel.
  static const String diagnosticsTitle = 'Diagnostics';

  /// The origin label of a diagnostics entry that came from the
  /// CURRENT snapshot (the document state the service
  /// reported for this principal).
  static const String diagnosticsOriginDocument = 'document';

  /// The origin label of a diagnostics entry that came from the
  /// remembered draft validation (the staged batch).
  static const String diagnosticsOriginDraft = 'draft';

  /// The origin label of a diagnostics entry that came from the
  /// last refused Apply (the validation answer is cleared
  /// by a refusal, so without this list the panel would go
  /// empty exactly when the reason matters).
  static const String diagnosticsOriginApply = 'apply';

  /// The hint of the diagnostics panel collapse toggle.
  static const String hintDiagnosticsToggle = 'Show or hide the diagnostics list';

  /// The hint of one issue row: reveal the path it addresses in the
  /// tree.
  static const String hintIssueReveal = 'Show this path in the tree';

  /// The severity icon text of an error issue. The full word is
  /// the icon so the meaning never rides on a color alone
  /// (`SPEC_.md` amendment 40).
  static const String severityError = 'ERROR';

  /// The severity icon text of a warning issue.
  static const String severityWarning = 'WARN';

  /// The label in front of a rendered source position
  /// (`line:column`, 1-based, `SPEC.md` amendment 26).
  static const String issuePositionLabel = 'at line';

  /// The note rendered instead of a source position when the
  /// raw source is not visible to this principal (SEC-01:
  /// a redacted document has no position to show; the
  /// path itself stays disclosed per the accepted T2C-SECR-02
  /// reading).
  static const String issuePositionHidden = 'position hidden';

  // -- the status line (slice 3d additions over the 3c toolbar) --

  /// The hint of the conflict chip: a revision conflict is pending;
  /// the chip scrolls to the banner.
  static const String hintConflictChip =
      'A revision conflict is pending; the banner offers Reload or Keep draft';

  /// The notice that the remembered validation no longer describes the
  /// current draft (the draft changed or the document was reloaded
  /// after the check).
  static const String statusValidationStale =
      'Validation is stale for the current draft';

  /// The label naming the source the snapshot was loaded
  /// from on the status line; the core's `loadedFrom` token
  /// follows it verbatim.
  static const String statusLoadedFrom = 'loaded from';

  /// The note that the snapshot is the in-memory placeholder of a
  /// document nothing was stored to yet (`loadedFrom: 'empty'`).
  static const String noteLoadedFromEmpty =
      'Nothing is stored yet; the first Apply creates the document';

  /// The note that the snapshot is the recovered last-known-good fallback, not
  /// the current file (`loadedFrom: 'lkg'`).
  static const String noteLoadedFromLkg =
      'Showing the last-known-good copy, not the current file';

  /// The note that the snapshot stands in for a source the engine
  /// refuses to load (`loadedFrom: 'invalid'`).
  static const String noteLoadedFromInvalid = 'The stored document is invalid';

  /// The note that the snapshot came from a non-file source; the
  /// adapter's own token follows in parentheses
  /// (`SPEC.md` amendment 28: the storage class is honestly stated).
  static const String noteLoadedFromAdapter = 'Loaded from a non-file source';
}
