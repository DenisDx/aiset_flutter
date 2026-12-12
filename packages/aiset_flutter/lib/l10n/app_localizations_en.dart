// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get leafExplicitNull => 'explicit null';

  @override
  String get leafFalse => 'false';

  @override
  String get leafTrue => 'true';

  @override
  String get leafZero => '0';

  @override
  String get leafEmptyString => '\"\"';

  @override
  String get leafAbsent => 'absent';

  @override
  String get indicatorDefaultApplied => 'default';

  @override
  String get shapeObject => '{…}';

  @override
  String get shapeArray => '[…]';

  @override
  String get hiddenSecretMask => '••••';

  @override
  String get indicatorRequired => 'required';

  @override
  String get indicatorReadOnly => 'read-only';

  @override
  String get indicatorConst => 'const';

  @override
  String get indicatorSecret => 'protected';

  @override
  String get indicatorInvalid => 'invalid';

  @override
  String get badgePending => 'pending';

  @override
  String get reasonSecretHidden => 'hidden: secret-read permission required';

  @override
  String get reasonNotEditable => 'not editable';

  @override
  String get editorHint => 'New value';

  @override
  String get actionCommit => 'Stage';

  @override
  String get actionCancel => 'Cancel';

  @override
  String get actionReveal => 'reveal';

  @override
  String get actionHide => 'hide';

  @override
  String get actionAddDisabled => 'add';

  @override
  String get actionRemove => 'remove';

  @override
  String get actionRename => 'rename';

  @override
  String get actionMoveUp => 'up';

  @override
  String get actionMoveDown => 'down';

  @override
  String get formKeyLabel => 'Key';

  @override
  String get formValueLabel => 'Value';

  @override
  String get formNewKeyLabel => 'New key';

  @override
  String get hintFormValue =>
      'Raw stored text (JSON5); \${VAR} tokens stay tokens';

  @override
  String get hintFormKey => 'The new key exactly as it will be stored';

  @override
  String get hintAddChild => 'Add an entry to this container (staged)';

  @override
  String get hintCreate => 'Create this entry (staged)';

  @override
  String get hintRemove => 'Remove this entry (staged)';

  @override
  String get hintRename => 'Rename this key (staged)';

  @override
  String get hintMoveUp => 'Move this item one position up (staged)';

  @override
  String get hintMoveDown => 'Move this item one position down (staged)';

  @override
  String get actionValidate => 'Validate';

  @override
  String get actionApply => 'Apply';

  @override
  String get actionRevert => 'Revert';

  @override
  String get actionReload => 'Reload';

  @override
  String get hintValidate => 'Check the staged changes against the service';

  @override
  String get hintApply => 'Apply all staged changes as one atomic batch';

  @override
  String get hintRevert => 'Discard all staged changes';

  @override
  String get hintReload => 'Reread the document from storage';

  @override
  String get toolbarDirty => 'unsaved changes';

  @override
  String get hintToolbarDirty => 'The draft holds changes not yet applied';

  @override
  String get statusApplied => 'Applied';

  @override
  String get statusApplyFailed => 'Saved, apply failed';

  @override
  String get statusUncertain => 'Uncertain';

  @override
  String get statusConflict => 'Conflict';

  @override
  String get statusRefused => 'Refused';

  @override
  String get statusReloadFailed => 'Reload failed';

  @override
  String get draftTitle => 'Pending changes';

  @override
  String get hintDraftToggle => 'Show or hide the staged operations';

  @override
  String get draftClear => 'Clear all';

  @override
  String get hintDraftClear => 'Drop every staged operation';

  @override
  String get draftRemove => 'remove';

  @override
  String get hintDraftRemove => 'Drop this staged operation from the draft';

  @override
  String get opSet => 'set';

  @override
  String get opAdd => 'add';

  @override
  String get opRemove => 'remove';

  @override
  String get opMove => 'move';

  @override
  String get opRename => 'rename';

  @override
  String get opDrop => 'drop';

  @override
  String get conflictTitle => 'The document changed elsewhere';

  @override
  String get conflictStoredLabel => 'Stored revision';

  @override
  String get conflictEditorLabel => 'Editor revision';

  @override
  String get actionAdopt => 'Reload';

  @override
  String get hintAdopt =>
      'Reread the document and keep the draft for a re-check';

  @override
  String get actionKeepStaged => 'Keep draft';

  @override
  String get hintKeepStaged =>
      'Dismiss this notice; the draft is kept and nothing retries';

  @override
  String get labelRoot => 'configuration';

  @override
  String get statusLoading => 'Loading settings…';

  @override
  String get glyphCollapsed => '+';

  @override
  String get glyphExpanded => '-';

  @override
  String get typeString => 'string';

  @override
  String get typeInt => 'int';

  @override
  String get typeNumber => 'number';

  @override
  String get typeBool => 'bool';

  @override
  String get typeEnum => 'enum';

  @override
  String get typeTemplate => 'template';

  @override
  String get typeObject => 'object';

  @override
  String get typeArray => 'array';

  @override
  String get typeUnion => 'union';

  @override
  String get typeAny => 'any';

  @override
  String get typeNull => 'null';

  @override
  String get typeUnknown => 'undeclared';

  @override
  String get searchHint => 'Search settings';

  @override
  String get actionSearchClear => 'Clear';

  @override
  String get hintSearchClear => 'Empty the search field and hide the results';

  @override
  String get searchResultsTitle => 'Search results';

  @override
  String get hintSearchResultsToggle => 'Show or hide the search results';

  @override
  String get searchNoResults => 'Nothing found';

  @override
  String get hintSearchResultReveal => 'Show this setting in the tree below';

  @override
  String get hintSearchResultRow => 'Search result';

  @override
  String get matchOnKey => 'key';

  @override
  String get matchOnPath => 'path';

  @override
  String get matchOnTitle => 'title';

  @override
  String get matchOnDescription => 'description';

  @override
  String get matchOnValue => 'value';

  @override
  String get revealNotVisible => 'Not visible in the tree';

  @override
  String get revealReasonWithheld =>
      'The document is not readable for this principal';

  @override
  String get revealReasonAbsent => 'Nothing is stored at this path yet';

  @override
  String get revealReasonUndeclared =>
      'This path is not declared by the descriptor';

  @override
  String get revealReasonNoSnapshot => 'No document is loaded yet';

  @override
  String get revealReasonUnknown => 'Reveal refused';

  @override
  String get diagnosticsTitle => 'Diagnostics';

  @override
  String get diagnosticsOriginDocument => 'document';

  @override
  String get diagnosticsOriginDraft => 'draft';

  @override
  String get diagnosticsOriginApply => 'apply';

  @override
  String get hintDiagnosticsToggle => 'Show or hide the diagnostics list';

  @override
  String get hintIssueReveal => 'Show this path in the tree';

  @override
  String get severityError => 'ERROR';

  @override
  String get severityWarning => 'WARN';

  @override
  String get issuePositionLabel => 'at line';

  @override
  String get issuePositionHidden => 'position hidden';

  @override
  String get hintConflictChip =>
      'A revision conflict is pending; the banner offers Reload or Keep draft';

  @override
  String get statusValidationStale =>
      'Validation is stale for the current draft';

  @override
  String get statusLoadedFrom => 'loaded from';

  @override
  String get noteLoadedFromEmpty =>
      'Nothing is stored yet; the first Apply creates the document';

  @override
  String get noteLoadedFromLkg =>
      'Showing the last-known-good copy, not the current file';

  @override
  String get noteLoadedFromInvalid => 'The stored document is invalid';

  @override
  String get noteLoadedFromAdapter => 'Loaded from a non-file source';

  @override
  String get actionShowSource => 'Source';

  @override
  String get hintSourceToggle => 'Show or hide the read-only source view';

  @override
  String get titleSourceSection => 'Source';

  @override
  String get titleDescriptorSection => 'Descriptor';

  @override
  String get hintDescriptorToggle => 'Show or hide the descriptor source text';

  @override
  String get statusSourceHidden =>
      'The raw source is not available to this principal';

  @override
  String get actionEdit => 'Edit';

  @override
  String get hintEdit =>
      'Edit the raw source and save it through the normal review and commit pipeline';

  @override
  String get hintEditDisabled => 'Requires the settings_write permission';

  @override
  String get actionSave => 'Save';

  @override
  String get hintSave =>
      'Validate the edited raw source, review it, and commit it as a whole document';

  @override
  String get hintSourceValidate =>
      'Check the edited raw text for problems without committing anything';

  @override
  String get hintSourceCancel =>
      'Discard the edited raw text and return to the stored document';

  @override
  String get sourceDirtyGuard =>
      'Save or discard your staged changes before editing the raw source — a raw save replaces the whole document.';

  @override
  String get actionExpandAll => 'Expand all';

  @override
  String get hintExpandAll =>
      'Show every container and its children in the tree';

  @override
  String get glyphExpandAll => '⊞';

  @override
  String get actionCollapseAll => 'Collapse all';

  @override
  String get hintCollapseAll =>
      'Hide the children of every container in the tree';

  @override
  String get glyphCollapseAll => '⊟';

  @override
  String get actionShowAbsent => 'Show absent keys';

  @override
  String get actionHideAbsent => 'Hide absent keys';

  @override
  String get hintShowAbsent =>
      'List declared keys that the document does not store yet, so they can be created by title';

  @override
  String get actionValuesAsText => 'Show values as text';

  @override
  String get actionValuesAsTree => 'Show values as fields';

  @override
  String get hintValuesAsText =>
      'Read every stored value as plain text instead of an editing field';

  @override
  String get actionOperations => 'Tools…';

  @override
  String get hintOperations =>
      'Tools: the raw source view, export, import, doctor and the last-known-good copy';

  @override
  String get actionImport => 'Import JSON5';

  @override
  String get hintImportDisabled =>
      'Import requires a host file picker or document reader that is not wired in this build.';

  @override
  String get actionExport => 'Export JSON5';

  @override
  String get hintExportDisabled =>
      'Export requires a host save or share destination that is not wired in this build.';

  @override
  String get actionDoctor => 'Doctor';

  @override
  String get hintDoctorDisabled => 'Doctor is wired in UI-2.';

  @override
  String get actionLkg => 'Last known good';

  @override
  String get hintLkgDisabled => 'Last known good panel is wired in UI-5.';

  @override
  String get panelClose => 'Close';

  @override
  String get doctorTitle => 'Doctor';

  @override
  String get hintDoctor => 'Diagnose the document';

  @override
  String get doctorBusy => 'Diagnosing…';

  @override
  String get doctorStatus => 'Status';

  @override
  String get doctorValid => 'Document is valid';

  @override
  String get doctorInvalid => 'Document is invalid';

  @override
  String get doctorStatusNote =>
      'The loaded-from and invalid-on-disk state stays on the editor status line; this panel does not repeat it.';

  @override
  String get doctorIssuesHeader => 'Issues';

  @override
  String get doctorSkipsHeader => 'Not repaired';

  @override
  String get doctorFixNone => 'Report-only — no automatic fix';

  @override
  String get doctorClassClamp => 'Clamp to a bound (clamp)';

  @override
  String get doctorClassCoerce => 'Convert type (coerce)';

  @override
  String get doctorClassDropUnknown => 'Drop undeclared key (drop_unknown)';

  @override
  String get doctorClassSelected => 'Selected';

  @override
  String get doctorClassUnselected => 'Not selected';

  @override
  String get doctorClassNote =>
      'Repairs are selected by CLASS: clearing one row of a class clears the whole class.';

  @override
  String get doctorSafeRepair => 'Safe repair (clamp only)';

  @override
  String get doctorApplyRepairs => 'Apply selected repairs';

  @override
  String get doctorConfirmIntro =>
      'The selected repair classes plan the repairs listed below; they are applied as one batch.';

  @override
  String get doctorConfirmDoc01 =>
      'If the document would still be invalid after these repairs, nothing is written';

  @override
  String get doctorAppliedOk => 'Repairs applied';

  @override
  String get doctorNotApplied => 'Nothing was written';

  @override
  String get doctorReread => 'Re-diagnose';

  @override
  String get doctorReloadReread => 'Reload & re-diagnose';

  @override
  String get doctorPermissionHint =>
      'This principal may not write the document, so no repair can be applied.';

  @override
  String get doctorSkipNotSelected => 'Not selected';

  @override
  String get doctorSkipForbidden => 'Permission missing';

  @override
  String get doctorSkipStillInvalid =>
      'Full repair not possible — nothing was repaired. Fix the remaining report-only issues by hand.';

  @override
  String get doctorSkipSecretSubtree => 'Secret subtree';

  @override
  String get doctorIssueFixed => 'Fixed';

  @override
  String get doctorRenameHint => 'Suggestion';

  @override
  String get hintExport => 'Export a copy of the saved document';

  @override
  String get exportTitle => 'Export JSON5';

  @override
  String get exportBusy => 'Preparing the copy…';

  @override
  String get exportSavedVersionNote =>
      'Exports the SAVED document only; the unsaved draft is not in the copy.';

  @override
  String get exportSecretsLabel => 'Include secret values (unsafe)';

  @override
  String get exportSecretsDisabledHint =>
      'Requires the settings_export_secret and settings_read_secret permissions.';

  @override
  String get exportSecretConfirmCheck =>
      'I understand this copy will contain the secret values in plain text';

  @override
  String get exportSecretStrippedLabel =>
      'This copy is a secret-stripped copy: secret fields and their subtrees are ABSENT (not redacted) so a later merged import will not overwrite local secrets.';

  @override
  String get exportWithSecretsLabel =>
      'This copy contains the secret values in plain text.';

  @override
  String get exportArraySecretNote =>
      'Note: with the default whole-array merge mode, a secret stored INSIDE an array is still overwritten by a later merged import — omission cannot express \'keep my array item\'. The amendment 49 array-merge modes and the `preserveLocalSecrets` pass close this limitation.';

  @override
  String get exportConfirmButton => 'Export';

  @override
  String get exportDone => 'Copy written';

  @override
  String get exportRefused => 'The copy was not written';

  @override
  String get hintImport => 'Import a JSON5 file into the saved document';

  @override
  String get importTitle => 'Import JSON5';

  @override
  String get importReading => 'Reading the selected source…';

  @override
  String get importPreviewing => 'Reviewing the merged result…';

  @override
  String get importMergeNote =>
      'The selected file is merged into the saved document; whole-document replacement is not offered here.';

  @override
  String get importSourceLabel => 'Selected source';

  @override
  String get importActionMerge => 'Merge into the saved document';

  @override
  String get importSecretsOutcome => 'What happens to local secrets';

  @override
  String get importShowDetails => 'Show details';

  @override
  String get importHideDetails => 'Hide details';

  @override
  String get importFlagsTitle => 'Merge flags';

  @override
  String get importPrefLabel => 'Conflict preference';

  @override
  String get importArrayModeLabel => 'Array merge mode';

  @override
  String get importLoadPrefLabel => 'Base document';

  @override
  String get importPreserveLabel => 'Preserve local secrets';

  @override
  String get importDiffTitle => 'Affected pointers';

  @override
  String get importDiffAdded => 'added';

  @override
  String get importDiffChanged => 'changed';

  @override
  String get importDiffRemoved => 'removed';

  @override
  String get importDiffEmpty => 'The merge changes nothing.';

  @override
  String get importCandidateTitle => 'Merged result';

  @override
  String get importCandidateHidden =>
      'The merged text is not available to this principal.';

  @override
  String get importCommitButton => 'Import and commit';

  @override
  String get importPermissionHint =>
      'This principal may not write the document, so the import cannot be committed.';

  @override
  String get importStaleReview =>
      'The document changed while you reviewed; nothing was overwritten. Reload and review again.';

  @override
  String get importReloadReview => 'Reload & review again';

  @override
  String get importDone => 'Import committed';

  @override
  String get importApplyFailed =>
      'Stored, but applying the new configuration failed';

  @override
  String get importRefused => 'The import was refused';

  @override
  String get importValueOn => 'on';

  @override
  String get importValueOff => 'off';

  @override
  String get hintLkg => 'Show the last-known-good status for this document';

  @override
  String get lkgTitle => 'Last known good';

  @override
  String get lkgLoading => 'Consulting the backup chain…';

  @override
  String get lkgOutcomeRecovered =>
      'A valid last-known-good copy is available.';

  @override
  String get lkgRecoveredNote =>
      'The copy is what the chain holds now, validated against this document\'s current descriptor at read time.';

  @override
  String get lkgOnRecoveredCopy =>
      'This session is currently showing a recovered copy, not the current file.';

  @override
  String get lkgRevisionLabel => 'Last-known-good revision';

  @override
  String get lkgUseAsImport => 'Use the recovered copy as Import source';

  @override
  String get lkgOutcomeAbsent => 'The backup chain has no saved copies yet.';

  @override
  String get lkgOutcomeUnavailable =>
      'This storage backend does not support last-known-good copies.';

  @override
  String get lkgOutcomeAllInvalid =>
      'Saved copies exist, but none of them validates against the current descriptor.';

  @override
  String get lkgOutcomeStorageError =>
      'The backup chain could not be consulted.';

  @override
  String get lkgCurrentUntouched =>
      'Nothing was changed: the current document is untouched.';

  @override
  String get lkgRetry => 'Retry';

  @override
  String get actionApplyChanges => 'Apply changes';

  @override
  String get actionDiscard => 'Discard';

  @override
  String get sectionDocumentTools => 'Document tools';

  @override
  String get hintDocumentTools =>
      'Document tools: the raw source view and rereading the document';

  @override
  String get detailsTechnicalShow => 'Details';

  @override
  String get detailsTechnicalHide => 'Hide details';

  @override
  String get hintTechnicalDetails =>
      'Technical details: the stored key and the type of each setting. Security, read-only, pending and error states stay visible either way.';

  @override
  String get glyphCopy => '⧉';

  @override
  String get copyAll => 'Copy all';
}
