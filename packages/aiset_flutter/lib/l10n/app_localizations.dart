import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations? of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations);
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[Locale('en')];

  /// The rendering of a stored explicit null.
  ///
  /// In en, this message translates to:
  /// **'explicit null'**
  String get leafExplicitNull;

  /// The rendering of a stored false (distinct from absence).
  ///
  /// In en, this message translates to:
  /// **'false'**
  String get leafFalse;

  /// The rendering of a stored true.
  ///
  /// In en, this message translates to:
  /// **'true'**
  String get leafTrue;

  /// The rendering of a stored zero — the bare digit keeps it distinct from an absent or a null row.
  ///
  /// In en, this message translates to:
  /// **'0'**
  String get leafZero;

  /// The rendering of a stored empty string: the quotes show it is "", not absence.
  ///
  /// In en, this message translates to:
  /// **'\"\"'**
  String get leafEmptyString;

  /// The rendering of an absent declared key.
  ///
  /// In en, this message translates to:
  /// **'absent'**
  String get leafAbsent;

  /// The suffix marking the effective value as a materialized descriptor default (the sixth state: default-applied).
  ///
  /// In en, this message translates to:
  /// **'default'**
  String get indicatorDefaultApplied;

  /// The value column of an object container.
  ///
  /// In en, this message translates to:
  /// **'{…}'**
  String get shapeObject;

  /// The value column of an array container.
  ///
  /// In en, this message translates to:
  /// **'[…]'**
  String get shapeArray;

  /// The fixed-length mask of a secret value (SPEC_.md amendment 44: NOT the value length, so the mask leaks nothing).
  ///
  /// In en, this message translates to:
  /// **'••••'**
  String get hiddenSecretMask;

  /// The marker of a required node.
  ///
  /// In en, this message translates to:
  /// **'required'**
  String get indicatorRequired;

  /// The marker of a read-only node.
  ///
  /// In en, this message translates to:
  /// **'read-only'**
  String get indicatorReadOnly;

  /// The marker of a const node.
  ///
  /// In en, this message translates to:
  /// **'const'**
  String get indicatorConst;

  /// The marker of a secret node (SPEC_.md amendment 44: the label that replaces any value text while masked).
  ///
  /// In en, this message translates to:
  /// **'protected'**
  String get indicatorSecret;

  /// The marker of a position the CURRENT snapshot reports an error issue for.
  ///
  /// In en, this message translates to:
  /// **'invalid'**
  String get indicatorInvalid;

  /// The badge on a row with a staged (set) operation.
  ///
  /// In en, this message translates to:
  /// **'pending'**
  String get badgePending;

  /// The reason a secret row shows no value for a reader without the secret-read permission (SPEC_.md amendment 44's minimal gate; stable text).
  ///
  /// In en, this message translates to:
  /// **'hidden: secret-read permission required'**
  String get reasonSecretHidden;

  /// The reason a row offers no editor although nothing else marks it (no write permission for this principal).
  ///
  /// In en, this message translates to:
  /// **'not editable'**
  String get reasonNotEditable;

  /// The placeholder of the inline scalar editor.
  ///
  /// In en, this message translates to:
  /// **'New value'**
  String get editorHint;

  /// The commit button of the inline scalar editor (it stages a draft operation; committing the batch is the staged-list slice's Apply button).
  ///
  /// In en, this message translates to:
  /// **'Stage'**
  String get actionCommit;

  /// The cancel button of the inline scalar editor.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get actionCancel;

  /// The reveal affordance of a masked secret row (present only when the value is already in this principal's authorized snapshot — amendment 44's read gate).
  ///
  /// In en, this message translates to:
  /// **'reveal'**
  String get actionReveal;

  /// The hide affordance that closes a revealed secret.
  ///
  /// In en, this message translates to:
  /// **'hide'**
  String get actionHide;

  /// The label of the add affordance. Slice 3b rendered it DISABLED on an absent row as a placeholder; slice 3c turned it into the real add command (the constant name stays for the migrated ARB key).
  ///
  /// In en, this message translates to:
  /// **'add'**
  String get actionAddDisabled;

  /// The label of the remove affordance on a row (stages a remove).
  ///
  /// In en, this message translates to:
  /// **'remove'**
  String get actionRemove;

  /// The label of the rename affordance on an object-member row.
  ///
  /// In en, this message translates to:
  /// **'rename'**
  String get actionRename;

  /// The label of the move-up affordance on an array-item row.
  ///
  /// In en, this message translates to:
  /// **'up'**
  String get actionMoveUp;

  /// The label of the move-down affordance on an array-item row.
  ///
  /// In en, this message translates to:
  /// **'down'**
  String get actionMoveDown;

  /// The key field label of the inline add form.
  ///
  /// In en, this message translates to:
  /// **'Key'**
  String get formKeyLabel;

  /// The value field label of the inline add form.
  ///
  /// In en, this message translates to:
  /// **'Value'**
  String get formValueLabel;

  /// The field label of the inline rename form.
  ///
  /// In en, this message translates to:
  /// **'New key'**
  String get formNewKeyLabel;

  /// The hint of the add form's value field: the text is stored-source text, a ${VAR} token included.
  ///
  /// In en, this message translates to:
  /// **'Raw stored text (JSON5); \${VAR} tokens stay tokens'**
  String get hintFormValue;

  /// The hint of the add/rename form's key field.
  ///
  /// In en, this message translates to:
  /// **'The new key exactly as it will be stored'**
  String get hintFormKey;

  /// The hint of the add-a-child affordance on a container row.
  ///
  /// In en, this message translates to:
  /// **'Add an entry to this container (staged)'**
  String get hintAddChild;

  /// The hint of the create affordance on an absent declared row.
  ///
  /// In en, this message translates to:
  /// **'Create this entry (staged)'**
  String get hintCreate;

  /// The hint of the remove affordance.
  ///
  /// In en, this message translates to:
  /// **'Remove this entry (staged)'**
  String get hintRemove;

  /// The hint of the rename affordance.
  ///
  /// In en, this message translates to:
  /// **'Rename this key (staged)'**
  String get hintRename;

  /// The hint of the move-up affordance.
  ///
  /// In en, this message translates to:
  /// **'Move this item one position up (staged)'**
  String get hintMoveUp;

  /// The hint of the move-down affordance.
  ///
  /// In en, this message translates to:
  /// **'Move this item one position down (staged)'**
  String get hintMoveDown;

  /// The Validate button: dry-runs the draft through the service.
  ///
  /// In en, this message translates to:
  /// **'Validate'**
  String get actionValidate;

  /// The Apply button: commits the whole draft as one batch.
  ///
  /// In en, this message translates to:
  /// **'Apply'**
  String get actionApply;

  /// The Revert button: drops the whole draft.
  ///
  /// In en, this message translates to:
  /// **'Revert'**
  String get actionRevert;

  /// The Reload button: rereads the document through the service.
  ///
  /// In en, this message translates to:
  /// **'Reload'**
  String get actionReload;

  /// The hint of the Validate button.
  ///
  /// In en, this message translates to:
  /// **'Check the staged changes against the service'**
  String get hintValidate;

  /// The hint of the Apply button.
  ///
  /// In en, this message translates to:
  /// **'Apply all staged changes as one atomic batch'**
  String get hintApply;

  /// The hint of the Revert button.
  ///
  /// In en, this message translates to:
  /// **'Discard all staged changes'**
  String get hintRevert;

  /// The hint of the Reload button.
  ///
  /// In en, this message translates to:
  /// **'Reread the document from storage'**
  String get hintReload;

  /// The chip marking an unsaved draft in the toolbar.
  ///
  /// In en, this message translates to:
  /// **'unsaved changes'**
  String get toolbarDirty;

  /// The hint of the dirty chip.
  ///
  /// In en, this message translates to:
  /// **'The draft holds changes not yet applied'**
  String get hintToolbarDirty;

  /// The apply outcome class label: the batch committed (AisetApplyStatus.applied).
  ///
  /// In en, this message translates to:
  /// **'Applied'**
  String get statusApplied;

  /// The apply outcome class label: stored but the host apply handler failed (SPEC.md amendment 8, apply_failed).
  ///
  /// In en, this message translates to:
  /// **'Saved, apply failed'**
  String get statusApplyFailed;

  /// The apply outcome class label: the commit outcome could not be established and was re-read (SPEC.md amendment 8).
  ///
  /// In en, this message translates to:
  /// **'Uncertain'**
  String get statusUncertain;

  /// The apply outcome class label: a revision conflict (REVISION_CONFLICT, SPEC.md amendment 8).
  ///
  /// In en, this message translates to:
  /// **'Conflict'**
  String get statusConflict;

  /// The apply outcome class label: any other refusal.
  ///
  /// In en, this message translates to:
  /// **'Refused'**
  String get statusRefused;

  /// The reload outcome label for a failed reread.
  ///
  /// In en, this message translates to:
  /// **'Reload failed'**
  String get statusReloadFailed;

  /// The title of the staged-operation draft panel.
  ///
  /// In en, this message translates to:
  /// **'Pending changes'**
  String get draftTitle;

  /// The hint of the draft panel collapse toggle.
  ///
  /// In en, this message translates to:
  /// **'Show or hide the staged operations'**
  String get hintDraftToggle;

  /// The clear-all button of the draft panel.
  ///
  /// In en, this message translates to:
  /// **'Clear all'**
  String get draftClear;

  /// The hint of the clear-all button.
  ///
  /// In en, this message translates to:
  /// **'Drop every staged operation'**
  String get hintDraftClear;

  /// The per-row remove button of the draft panel.
  ///
  /// In en, this message translates to:
  /// **'remove'**
  String get draftRemove;

  /// The hint of a draft row's remove button.
  ///
  /// In en, this message translates to:
  /// **'Drop this staged operation from the draft'**
  String get hintDraftRemove;

  /// The operation-kind label of a staged set.
  ///
  /// In en, this message translates to:
  /// **'set'**
  String get opSet;

  /// The operation-kind label of a staged add.
  ///
  /// In en, this message translates to:
  /// **'add'**
  String get opAdd;

  /// The operation-kind label of a staged remove.
  ///
  /// In en, this message translates to:
  /// **'remove'**
  String get opRemove;

  /// The operation-kind label of a staged move.
  ///
  /// In en, this message translates to:
  /// **'move'**
  String get opMove;

  /// The operation-kind label of a staged rename.
  ///
  /// In en, this message translates to:
  /// **'rename'**
  String get opRename;

  /// The operation-kind label of a staged drop.
  ///
  /// In en, this message translates to:
  /// **'drop'**
  String get opDrop;

  /// The title of the persistent revision-conflict banner.
  ///
  /// In en, this message translates to:
  /// **'The document changed elsewhere'**
  String get conflictTitle;

  /// The label of the stored (current) revision in the banner.
  ///
  /// In en, this message translates to:
  /// **'Stored revision'**
  String get conflictStoredLabel;

  /// The label of the editor-side revision in the banner.
  ///
  /// In en, this message translates to:
  /// **'Editor revision'**
  String get conflictEditorLabel;

  /// The banner's adopt action: reload the fresh source, keeping the draft.
  ///
  /// In en, this message translates to:
  /// **'Reload'**
  String get actionAdopt;

  /// The hint of the banner's adopt action.
  ///
  /// In en, this message translates to:
  /// **'Reread the document and keep the draft for a re-check'**
  String get hintAdopt;

  /// The banner's keep-staged action: dismiss the banner without dropping the draft and without any automatic retry.
  ///
  /// In en, this message translates to:
  /// **'Keep draft'**
  String get actionKeepStaged;

  /// The hint of the keep-staged action.
  ///
  /// In en, this message translates to:
  /// **'Dismiss this notice; the draft is kept and nothing retries'**
  String get hintKeepStaged;

  /// The label of the root row when the descriptor gives it no title.
  ///
  /// In en, this message translates to:
  /// **'configuration'**
  String get labelRoot;

  /// The loading placeholder while the first snapshot load runs.
  ///
  /// In en, this message translates to:
  /// **'Loading settings…'**
  String get statusLoading;

  /// The expand glyph of a collapsed container row.
  ///
  /// In en, this message translates to:
  /// **'+'**
  String get glyphCollapsed;

  /// The collapse glyph of an expanded container row.
  ///
  /// In en, this message translates to:
  /// **'-'**
  String get glyphExpanded;

  /// The chip for a string leaf.
  ///
  /// In en, this message translates to:
  /// **'string'**
  String get typeString;

  /// The chip for an int leaf.
  ///
  /// In en, this message translates to:
  /// **'int'**
  String get typeInt;

  /// The chip for a number leaf.
  ///
  /// In en, this message translates to:
  /// **'number'**
  String get typeNumber;

  /// The chip for a bool leaf.
  ///
  /// In en, this message translates to:
  /// **'bool'**
  String get typeBool;

  /// The chip for a node that declares an enum.
  ///
  /// In en, this message translates to:
  /// **'enum'**
  String get typeEnum;

  /// The chip for an environment-placeholder template leaf.
  ///
  /// In en, this message translates to:
  /// **'template'**
  String get typeTemplate;

  /// The chip for an object container.
  ///
  /// In en, this message translates to:
  /// **'object'**
  String get typeObject;

  /// The chip for an array container.
  ///
  /// In en, this message translates to:
  /// **'array'**
  String get typeArray;

  /// The chip for a union node.
  ///
  /// In en, this message translates to:
  /// **'union'**
  String get typeUnion;

  /// The chip for an any node.
  ///
  /// In en, this message translates to:
  /// **'any'**
  String get typeAny;

  /// The chip for a node typed explicit-null.
  ///
  /// In en, this message translates to:
  /// **'null'**
  String get typeNull;

  /// The fallback chip for a node with no governing declaration.
  ///
  /// In en, this message translates to:
  /// **'undeclared'**
  String get typeUnknown;

  /// The hint (accessible name and semantics label) of the search input. Amendment 40 forbids a visible placeholder as the only carrier of meaning, so the field carries no placeholder widget at all and this text is its name.
  ///
  /// In en, this message translates to:
  /// **'Search settings'**
  String get searchHint;

  /// The label of the button that empties the search field.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get actionSearchClear;

  /// The hint of the search clear button.
  ///
  /// In en, this message translates to:
  /// **'Empty the search field and hide the results'**
  String get hintSearchClear;

  /// The title line of the search results panel, with the result count.
  ///
  /// In en, this message translates to:
  /// **'Search results'**
  String get searchResultsTitle;

  /// The hint of the search-results panel collapse toggle.
  ///
  /// In en, this message translates to:
  /// **'Show or hide the search results'**
  String get hintSearchResultsToggle;

  /// The message shown when the query matches nothing.
  ///
  /// In en, this message translates to:
  /// **'Nothing found'**
  String get searchNoResults;

  /// The hint of one search-result row: tapping it reveals the matching setting in the tree.
  ///
  /// In en, this message translates to:
  /// **'Show this setting in the tree below'**
  String get hintSearchResultReveal;

  /// The accessible label of one search-result row; the [path] and the row's own text carry the meaning.
  ///
  /// In en, this message translates to:
  /// **'Search result'**
  String get hintSearchResultRow;

  /// The chip naming a result matched on its key.
  ///
  /// In en, this message translates to:
  /// **'key'**
  String get matchOnKey;

  /// The chip naming a result matched on its path.
  ///
  /// In en, this message translates to:
  /// **'path'**
  String get matchOnPath;

  /// The chip naming a result matched on its title.
  ///
  /// In en, this message translates to:
  /// **'title'**
  String get matchOnTitle;

  /// The chip naming a result matched on its description.
  ///
  /// In en, this message translates to:
  /// **'description'**
  String get matchOnDescription;

  /// The chip naming a result matched on its stored value text.
  ///
  /// In en, this message translates to:
  /// **'value'**
  String get matchOnValue;

  /// The reveal feedback when the target row is not rendered at all (collapsed away or inside a hidden subtree); an ordinary reveal expands the ancestors so this normally cannot happen.
  ///
  /// In en, this message translates to:
  /// **'Not visible in the tree'**
  String get revealNotVisible;

  /// The reveal feedback for a whole document withheld from this principal (AisetRevealReason.withheld); no position inside it resolves.
  ///
  /// In en, this message translates to:
  /// **'The document is not readable for this principal'**
  String get revealReasonWithheld;

  /// AisetRevealReason.redactedSecret answers with the existing [reasonSecretHidden]; the mapping lives in the reveal feedback of editor_search.dart. The reveal feedback for a declared position the current authorized view holds no value at (AisetRevealReason.absent).
  ///
  /// In en, this message translates to:
  /// **'Nothing is stored at this path yet'**
  String get revealReasonAbsent;

  /// The reveal feedback for a path the descriptor governs nowhere (AisetRevealReason.undeclared).
  ///
  /// In en, this message translates to:
  /// **'This path is not declared by the descriptor'**
  String get revealReasonUndeclared;

  /// The reveal feedback when the controller has no snapshot loaded (AisetRevealReason.noSnapshot).
  ///
  /// In en, this message translates to:
  /// **'No document is loaded yet'**
  String get revealReasonNoSnapshot;

  /// The fallback reveal message for an unmapped reason token: the stable reason itself is rendered with it, so the surface never stays silent and never guesses.
  ///
  /// In en, this message translates to:
  /// **'Reveal refused'**
  String get revealReasonUnknown;

  /// The title of the diagnostics panel.
  ///
  /// In en, this message translates to:
  /// **'Diagnostics'**
  String get diagnosticsTitle;

  /// The origin label of a diagnostics entry that came from the CURRENT snapshot (the document state the service reported for this principal).
  ///
  /// In en, this message translates to:
  /// **'document'**
  String get diagnosticsOriginDocument;

  /// The origin label of a diagnostics entry that came from the remembered draft validation (the staged batch).
  ///
  /// In en, this message translates to:
  /// **'draft'**
  String get diagnosticsOriginDraft;

  /// The origin label of a diagnostics entry that came from the last refused Apply (the validation answer is cleared by a refusal, so without this list the panel would go empty exactly when the reason matters).
  ///
  /// In en, this message translates to:
  /// **'apply'**
  String get diagnosticsOriginApply;

  /// The hint of the diagnostics panel collapse toggle.
  ///
  /// In en, this message translates to:
  /// **'Show or hide the diagnostics list'**
  String get hintDiagnosticsToggle;

  /// The hint of one issue row: reveal the path it addresses in the tree.
  ///
  /// In en, this message translates to:
  /// **'Show this path in the tree'**
  String get hintIssueReveal;

  /// The severity icon text of an error issue. The full word is the icon so the meaning never rides on a color alone (SPEC_.md amendment 40).
  ///
  /// In en, this message translates to:
  /// **'ERROR'**
  String get severityError;

  /// The severity icon text of a warning issue.
  ///
  /// In en, this message translates to:
  /// **'WARN'**
  String get severityWarning;

  /// The label in front of a rendered source position (line:column, 1-based, SPEC.md amendment 26).
  ///
  /// In en, this message translates to:
  /// **'at line'**
  String get issuePositionLabel;

  /// The note rendered instead of a source position when the raw source is not visible to this principal (SEC-01: a redacted document has no position to show; the path itself stays disclosed per the accepted T2C-SECR-02 reading).
  ///
  /// In en, this message translates to:
  /// **'position hidden'**
  String get issuePositionHidden;

  /// The hint of the conflict chip: a revision conflict is pending; the chip scrolls to the banner.
  ///
  /// In en, this message translates to:
  /// **'A revision conflict is pending; the banner offers Reload or Keep draft'**
  String get hintConflictChip;

  /// The notice that the remembered validation no longer describes the current draft (the draft changed or the document was reloaded after the check).
  ///
  /// In en, this message translates to:
  /// **'Validation is stale for the current draft'**
  String get statusValidationStale;

  /// The label naming the source the snapshot was loaded from on the status line; the core's loadedFrom token follows it verbatim.
  ///
  /// In en, this message translates to:
  /// **'loaded from'**
  String get statusLoadedFrom;

  /// The note that the snapshot is the in-memory placeholder of a document nothing was stored to yet (loadedFrom: 'empty').
  ///
  /// In en, this message translates to:
  /// **'Nothing is stored yet; the first Apply creates the document'**
  String get noteLoadedFromEmpty;

  /// The note that the snapshot is the recovered last-known-good fallback, not the current file (loadedFrom: 'lkg').
  ///
  /// In en, this message translates to:
  /// **'Showing the last-known-good copy, not the current file'**
  String get noteLoadedFromLkg;

  /// The note that the snapshot stands in for a source the engine refuses to load (loadedFrom: 'invalid').
  ///
  /// In en, this message translates to:
  /// **'The stored document is invalid'**
  String get noteLoadedFromInvalid;

  /// The note that the snapshot came from a non-file source; the adapter's own token follows in parentheses (SPEC.md amendment 28: the storage class is honestly stated).
  ///
  /// In en, this message translates to:
  /// **'Loaded from a non-file source'**
  String get noteLoadedFromAdapter;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
