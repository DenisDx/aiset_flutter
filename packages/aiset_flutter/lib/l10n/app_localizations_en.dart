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
}
