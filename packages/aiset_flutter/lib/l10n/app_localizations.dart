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

  /// The toolbar command opening the read-only raw source view (SPEC.md amendment 14; slice 4d). There is no separate descriptor command: the descriptor sub-section rides inside this panel when the principal holds settings_descriptor_raw.
  ///
  /// In en, this message translates to:
  /// **'Source'**
  String get actionShowSource;

  /// The hint of the raw source panel collapse toggle.
  ///
  /// In en, this message translates to:
  /// **'Show or hide the read-only source view'**
  String get hintSourceToggle;

  /// The header of the read-only raw source text section (SPEC.md amendment 14; the lossless stored text with comments and formatting).
  ///
  /// In en, this message translates to:
  /// **'Source'**
  String get titleSourceSection;

  /// The header of the raw descriptor source text sub-section (SPEC.md amendment 14; only rendered when the principal holds settings_descriptor_raw).
  ///
  /// In en, this message translates to:
  /// **'Descriptor'**
  String get titleDescriptorSection;

  /// The hint of the descriptor sub-section collapse toggle.
  ///
  /// In en, this message translates to:
  /// **'Show or hide the descriptor source text'**
  String get hintDescriptorToggle;

  /// The honest empty answer of the raw source view when the snapshot withholds the source text (SEC-01: a document with a secret subtree the principal may not read has no visible source; no new redaction mechanism is introduced).
  ///
  /// In en, this message translates to:
  /// **'The raw source is not available to this principal'**
  String get statusSourceHidden;

  /// The label of the header command `source-edit` inside the read-only raw source panel (SPEC.md §15 'raw source editor'; proposal_ui_update1.md §8, round ui-r3). The SAME panel is the read view and, after this command, the editor: no separate menu entry exists, because the editable view is the read view turned editable (R3).
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get actionEdit;

  /// The hint `source-edit` publishes to semantics (amendment 40).
  ///
  /// In en, this message translates to:
  /// **'Edit the raw source and save it through the normal review and commit pipeline'**
  String get hintEdit;

  /// The hint `source-edit` publishes when the principal may not write: the command is present, greyed and inert, and its hint names the missing permission (the §D0 disabled-affordance rule).
  ///
  /// In en, this message translates to:
  /// **'Requires the settings_write permission'**
  String get hintEditDisabled;

  /// The label of `source-save` inside the raw source editor (ui-r3): validate the edited text, then hand the whole document to the existing review and commit pipeline. Distinct from `toolbar-apply` (Apply changes), which commits the structured draft; the two never operate together, because the raw editor is reachable only while the draft is empty.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get actionSave;

  /// The hint `source-save` publishes to semantics (amendment 40).
  ///
  /// In en, this message translates to:
  /// **'Validate the edited raw source, review it, and commit it as a whole document'**
  String get hintSave;

  /// The hint of `source-validate`, whose visible label reuses `actionValidate`. Deliberately NOT `hintValidate` (which describes the staged-draft check): amendment 40 requires the hint to say what THIS control does, and a raw-text check commits nothing.
  ///
  /// In en, this message translates to:
  /// **'Check the edited raw text for problems without committing anything'**
  String get hintSourceValidate;

  /// The hint of `source-cancel`, whose visible label reuses `actionCancel`.
  ///
  /// In en, this message translates to:
  /// **'Discard the edited raw text and return to the stored document'**
  String get hintSourceCancel;

  /// The message shown when `source-edit` is pressed while the draft holds staged operations (ui-r3 dirty guard, the user's addition recorded in proposal_ui_update1.md §8): a raw save commits a WHOLE document, so keeping the draft editable at the same time would silently discard it. The command refuses with its reason instead of half-opening the editor.
  ///
  /// In en, this message translates to:
  /// **'Save or discard your staged changes before editing the raw source — a raw save replaces the whole document.'**
  String get sourceDirtyGuard;

  /// The `Tools…` menu entry that opens every container in the tree (report2/AISET-6; controller `expandAll()`). Its word form lives in the menu; the quick toolbar button (key `toolbar-expand-all`) shows `glyphExpandAll` and names itself with `hintExpandAll` (the `SPEC_.md` icon-only quick-button amendment).
  ///
  /// In en, this message translates to:
  /// **'Expand all'**
  String get actionExpandAll;

  /// The hint BOTH the `Tools…` Expand-all menu entry AND the `toolbar-expand-all` quick button publish to semantics and show as the long-press/hover tooltip (amendment 40: one resource, so the two duplicates can never drift).
  ///
  /// In en, this message translates to:
  /// **'Show every container and its children in the tree'**
  String get hintExpandAll;

  /// The visible text glyph of the `toolbar-expand-all` quick button (a small square command in the pinned command row). A TEXT glyph, never a Material `Icons.*` symbol: the library renders bare and must not require Material (SPEC.md §17). Shipped precedent: `glyphCopy` and `glyphExpanded`/`glyphCollapsed`. The full word stays reachable through `hintExpandAll` (tooltip + semantics).
  ///
  /// In en, this message translates to:
  /// **'⊞'**
  String get glyphExpandAll;

  /// The `Tools…` menu entry that closes every container in the tree (report2/AISET-6; controller `collapseAll()`). Word form in the menu; the quick toolbar button (key `toolbar-collapse-all`) shows `glyphCollapseAll` and names itself with `hintCollapseAll`.
  ///
  /// In en, this message translates to:
  /// **'Collapse all'**
  String get actionCollapseAll;

  /// The hint BOTH the `Tools…` Collapse-all menu entry AND the `toolbar-collapse-all` quick button publish to semantics and show as the long-press/hover tooltip (amendment 40; one resource shared by the duplicate).
  ///
  /// In en, this message translates to:
  /// **'Hide the children of every container in the tree'**
  String get hintCollapseAll;

  /// The visible text glyph of the `toolbar-collapse-all` quick button. Same rule as `glyphExpandAll`: a TEXT glyph, never a Material `Icons.*` symbol (SPEC.md §17); the word is reachable through `hintCollapseAll`.
  ///
  /// In en, this message translates to:
  /// **'⊟'**
  String get glyphCollapseAll;

  /// The `Tools…` menu entry that turns on the declared-but-absent view (report1/AISET-3; controller `showAbsent`). A label-FLIP pair with `actionHideAbsent`, the shipped technical-details precedent.
  ///
  /// In en, this message translates to:
  /// **'Show absent keys'**
  String get actionShowAbsent;

  /// The ON state of the `Tools…` absent-keys toggle (`actionShowAbsent` is its OFF state).
  ///
  /// In en, this message translates to:
  /// **'Hide absent keys'**
  String get actionHideAbsent;

  /// The ONE hint resource both states of the absent-keys toggle publish to semantics and show on long press/hover (amendment 40: the state names itself, the hint stays stable and is translated once).
  ///
  /// In en, this message translates to:
  /// **'List declared keys that the document does not store yet, so they can be created by title'**
  String get hintShowAbsent;

  /// The `Tools…` menu entry that turns on the amendment-15 values-as-text view (controller `valuesAsText`). A label-FLIP pair with `actionValuesAsTree`; the coordinator found it on disk to have the SAME defect as report1/AISET-3 (getter+setter+notify exist, no widget writes it).
  ///
  /// In en, this message translates to:
  /// **'Show values as text'**
  String get actionValuesAsText;

  /// The ON state of the values-as-text toggle (`actionValuesAsText` is its OFF state, the field editor).
  ///
  /// In en, this message translates to:
  /// **'Show values as fields'**
  String get actionValuesAsTree;

  /// The ONE hint resource both states of the values-as-text toggle publish to semantics and show on long press/hover (amendment 40). Masking rules of the `SPEC_.md` amendment 44 apply to whatever this view renders.
  ///
  /// In en, this message translates to:
  /// **'Read every stored value as plain text instead of an editing field'**
  String get hintValuesAsText;

  /// The label of the single `toolbar-tools` overflow command that opens the document-operations menu (`proposal_ui_update1.md` §7): the raw Source view, Export JSON5, Import JSON5, Doctor and Last known good. It replaces the two former inline overflow buttons, so the label stays short and the full content is named by `hintOperations`.
  ///
  /// In en, this message translates to:
  /// **'Tools…'**
  String get actionOperations;

  /// The hint the `toolbar-tools` command publishes to semantics (amendment 40): it names every entry the menu holds, because the visible label is deliberately short.
  ///
  /// In en, this message translates to:
  /// **'Tools: the raw source view, export, import, doctor and the last-known-good copy'**
  String get hintOperations;

  /// The overflow entry of the Import JSON5 operation (SPEC.md amendment 14, stage-4 D1). UI-1 ships the command entry; the panel body and the host reader seam arrive with UI-4.
  ///
  /// In en, this message translates to:
  /// **'Import JSON5'**
  String get actionImport;

  /// The honest disabled hint of the Import entry: no host reader seam is wired, so the command does nothing rather than simulate a picker (proposal_stage4_service_operations.md §D0, 'no seam means a disabled command, never a fake').
  ///
  /// In en, this message translates to:
  /// **'Import requires a host file picker or document reader that is not wired in this build.'**
  String get hintImportDisabled;

  /// The overflow entry of the Export JSON5 operation (SPEC.md amendment 14, stage-4 D2). UI-1 ships the command entry; the panel body and the host sink seam arrive with UI-3.
  ///
  /// In en, this message translates to:
  /// **'Export JSON5'**
  String get actionExport;

  /// The honest disabled hint of the Export entry: no host sink seam is wired, so the command does nothing rather than simulate a save (proposal_stage4_service_operations.md §D0).
  ///
  /// In en, this message translates to:
  /// **'Export requires a host save or share destination that is not wired in this build.'**
  String get hintExportDisabled;

  /// The overflow entry of the Doctor operation (SPEC.md amendment 14, stage-4 D3). UI-1 ships the disabled command entry; the panel body and the seam wiring arrive with UI-2.
  ///
  /// In en, this message translates to:
  /// **'Doctor'**
  String get actionDoctor;

  /// The disabled hint of the Doctor entry during UI-1: the scaffold exists but the panel is not wired yet, so the entry is present-but-disabled until slice UI-2 enables it (proposal_stage4_service_operations.md §D0).
  ///
  /// In en, this message translates to:
  /// **'Doctor is wired in UI-2.'**
  String get hintDoctorDisabled;

  /// The overflow entry of the Last known good operation (SPEC.md amendment 14, stage-4 D4). UI-1 ships the disabled command entry; the panel body arrives with slice UI-5.
  ///
  /// In en, this message translates to:
  /// **'Last known good'**
  String get actionLkg;

  /// The disabled hint of the Last known good entry during UI-1: the entry is present-but-disabled until slice UI-5 wires its panel (proposal_stage4_service_operations.md §D0).
  ///
  /// In en, this message translates to:
  /// **'Last known good panel is wired in UI-5.'**
  String get hintLkgDisabled;

  /// The shared close affordance label of the AisetEditorPanel scaffold (stage-4 §D0). One resource for every panel's Close button so the label never diverges between panels.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get panelClose;

  /// The title of the inline Doctor panel (stage-4 §D3, SPEC.md amendment 14): the read-only diagnosis surface.
  ///
  /// In en, this message translates to:
  /// **'Doctor'**
  String get doctorTitle;

  /// The hint (accessible name) of the enabled Doctor overflow entry (stage-4 §D0, amendment 40): it opens the read-only diagnosis panel; repairs require an explicit later action.
  ///
  /// In en, this message translates to:
  /// **'Diagnose the document'**
  String get hintDoctor;

  /// The in-flight line of the Doctor panel while the report-only diagnosis runs (stage-4 §D3).
  ///
  /// In en, this message translates to:
  /// **'Diagnosing…'**
  String get doctorBusy;

  /// The status section header of the Doctor panel (stage-4 §D3).
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get doctorStatus;

  /// The Doctor status line when the diagnosis reports the document valid (stage-4 §D3).
  ///
  /// In en, this message translates to:
  /// **'Document is valid'**
  String get doctorValid;

  /// The Doctor status line when the diagnosis reports the document invalid (stage-4 §D3).
  ///
  /// In en, this message translates to:
  /// **'Document is invalid'**
  String get doctorInvalid;

  /// The one-line note in the Doctor status section pointing at the editor's EXISTING loaded-from/invalid-on-disk ownership, so the fact shows once (stage-4 §D3).
  ///
  /// In en, this message translates to:
  /// **'The loaded-from and invalid-on-disk state stays on the editor status line; this panel does not repeat it.'**
  String get doctorStatusNote;

  /// The issues section header of the Doctor panel (stage-4 §D3).
  ///
  /// In en, this message translates to:
  /// **'Issues'**
  String get doctorIssuesHeader;

  /// The skips section header of the Doctor panel listing positions the diagnosis could not or did not repair (stage-4 §D3).
  ///
  /// In en, this message translates to:
  /// **'Not repaired'**
  String get doctorSkipsHeader;

  /// The chip on a Doctor issue row that has no automatic repair class (stage-4 §D3, amendment 13: never fixed with invented values).
  ///
  /// In en, this message translates to:
  /// **'Report-only — no automatic fix'**
  String get doctorFixNone;

  /// The chip for a Doctor issue row whose fix class is 'clamp' (§D3): the core's `clamp` class (proposal §B2): bound values to min/max.
  ///
  /// In en, this message translates to:
  /// **'Clamp to a bound (clamp)'**
  String get doctorClassClamp;

  /// The chip for a Doctor issue row whose fix class is 'coerce' (§D3): the core's `coerce` class (§B2): safe numeric/boolean literal conversions.
  ///
  /// In en, this message translates to:
  /// **'Convert type (coerce)'**
  String get doctorClassCoerce;

  /// The chip for a Doctor issue row whose fix class is 'drop_unknown' (§D3): the core's `drop_unknown` class (§B2): remove undeclared keys.
  ///
  /// In en, this message translates to:
  /// **'Drop undeclared key (drop_unknown)'**
  String get doctorClassDropUnknown;

  /// The chip on a class-checkbox when that class is ON (§D3 'three class checkboxes'); the class name comes from the core (`AisetDoctorFixClass.label`) and is NOT a chrome string.
  ///
  /// In en, this message translates to:
  /// **'Selected'**
  String get doctorClassSelected;

  /// The chip on a class-checkbox when that class is OFF (§D3 'three class checkboxes'); the class name comes from the core and is NOT a chrome string.
  ///
  /// In en, this message translates to:
  /// **'Not selected'**
  String get doctorClassUnselected;

  /// The §D3 note: the core `doctor` API accepts CLASSES, not per-item selections (proposal §B1, design B1's `AisetDoctorFixRequest.classes`). The UI says this honestly to the user rather than pretending to offer per-item control.
  ///
  /// In en, this message translates to:
  /// **'Repairs are selected by CLASS: clearing one row of a class clears the whole class.'**
  String get doctorClassNote;

  /// The 'safe auto-repair' command label (§D3, proposal §B1 'SAFE_CLASSES = (clamp)').
  ///
  /// In en, this message translates to:
  /// **'Safe repair (clamp only)'**
  String get doctorSafeRepair;

  /// The 'apply repair batch' command label (§D3).
  ///
  /// In en, this message translates to:
  /// **'Apply selected repairs'**
  String get doctorApplyRepairs;

  /// The confirmation intro line (§D3 'the panel lists, for confirmation, the concrete repairs that selection plans').
  ///
  /// In en, this message translates to:
  /// **'The selected repair classes plan the repairs listed below; they are applied as one batch.'**
  String get doctorConfirmIntro;

  /// The §D3 / proposal §B5 pre-apply note: DOC-01 all-repaired-or-nothing gate.
  ///
  /// In en, this message translates to:
  /// **'If the document would still be invalid after these repairs, nothing is written'**
  String get doctorConfirmDoc01;

  /// The success line after `applied:true` (§D3); the new revision token is core data, not chrome text.
  ///
  /// In en, this message translates to:
  /// **'Repairs applied'**
  String get doctorAppliedOk;

  /// The honest zero-write line after `applied:false` (§D3); paired with the DOC-01 banner text.
  ///
  /// In en, this message translates to:
  /// **'Nothing was written'**
  String get doctorNotApplied;

  /// The 'run the diagnosis again' command label (§D3 'refresh'); used when the report is stale but the tree is fine.
  ///
  /// In en, this message translates to:
  /// **'Re-diagnose'**
  String get doctorReread;

  /// The recovery command after a REVISION_CONFLICT throw (§D3): reload through the controller, then run the report-only diagnosis again.
  ///
  /// In en, this message translates to:
  /// **'Reload & re-diagnose'**
  String get doctorReloadReread;

  /// The hint on the disabled Apply command when the principal lacks `settings_write` (§D3 'Apply control is enabled only when canWrite').
  ///
  /// In en, this message translates to:
  /// **'This principal may not write the document, so no repair can be applied.'**
  String get doctorPermissionHint;

  /// The classified chip on a skip row whose core reason begins 'class not requested:' (§D3). Benign, expected on a report-only run.
  ///
  /// In en, this message translates to:
  /// **'Not selected'**
  String get doctorSkipNotSelected;

  /// The classified chip on a skip row whose core reason begins 'forbidden:' (§D3, §B4 no-`settings_write` posture).
  ///
  /// In en, this message translates to:
  /// **'Permission missing'**
  String get doctorSkipForbidden;

  /// The DOC-01 banner line in the skip list (§D3). Must NOT render as a partial success.
  ///
  /// In en, this message translates to:
  /// **'Full repair not possible — nothing was repaired. Fix the remaining report-only issues by hand.'**
  String get doctorSkipStillInvalid;

  /// The classified chip on a skip row whose core reason contains 'is a secret subtree' (§D3, §B4 delegated-write posture).
  ///
  /// In en, this message translates to:
  /// **'Secret subtree'**
  String get doctorSkipSecretSubtree;

  /// The chip shown on a row whose `resolved: true` (§D3 'A `resolved: true` row is shown as fixed' — the flag only appears on a post-apply report).
  ///
  /// In en, this message translates to:
  /// **'Fixed'**
  String get doctorIssueFixed;

  /// The info-line label for an issue's `suggestion` field (§D3, proposal §B2 rename hint shape: 'did you mean X? (rename it instead of deleting)'). INFORMATION ONLY — never becomes a staged op.
  ///
  /// In en, this message translates to:
  /// **'Suggestion'**
  String get doctorRenameHint;

  /// The hint of the enabled Export overflow entry (stage-4 §D0/§D2, amendment 40): the entry opens the export-options panel; nothing is written until the user confirms.
  ///
  /// In en, this message translates to:
  /// **'Export a copy of the saved document'**
  String get hintExport;

  /// The title of the inline Export panel (stage-4 §D2, amendment 14): the read/write-surface that asks the host to save or share a copy of the SAVED document.
  ///
  /// In en, this message translates to:
  /// **'Export JSON5'**
  String get exportTitle;

  /// The in-flight line of the Export panel while the export is being built or handed to the host sink (stage-4 §D2).
  ///
  /// In en, this message translates to:
  /// **'Preparing the copy…'**
  String get exportBusy;

  /// The §D2 fixed note shown when the editor has a non-empty draft: export always writes the SAVED source; the uncommitted draft never reaches the copy (4b's decision).
  ///
  /// In en, this message translates to:
  /// **'Exports the SAVED document only; the unsaved draft is not in the copy.'**
  String get exportSavedVersionNote;

  /// The label of the `exportSecrets` toggle in the Export panel (stage-4 §D2, SPEC.md amendment 12 + SPEC_.md 45). OFF by default; the ON direction needs two permissions AND a separate confirm.
  ///
  /// In en, this message translates to:
  /// **'Include secret values (unsafe)'**
  String get exportSecretsLabel;

  /// The honest hint shown on the disabled `exportSecrets` toggle when the principal holds neither or only one of the two required permissions (stage-4 §D2 item 2; §D0 'naming exactly what is missing').
  ///
  /// In en, this message translates to:
  /// **'Requires the settings_export_secret and settings_read_secret permissions.'**
  String get exportSecretsDisabledHint;

  /// The mandatory confirm the user must tick before the Export command becomes enabled in the `exportSecrets=ON` direction (stage-4 §D2 item 3, amendment 12's separate-secret-policy + amendment 45's explicit-ON contract).
  ///
  /// In en, this message translates to:
  /// **'I understand this copy will contain the secret values in plain text'**
  String get exportSecretConfirmCheck;

  /// The §D2/§4b label the panel and the sink request BOTH carry when the core answered `secretStripped: true` (amendment 45's labeling obligation). The label is DERIVED from the core's flag, never guessed by the UI.
  ///
  /// In en, this message translates to:
  /// **'This copy is a secret-stripped copy: secret fields and their subtrees are ABSENT (not redacted) so a later merged import will not overwrite local secrets.'**
  String get exportSecretStrippedLabel;

  /// The §D2/§4b label carried on a `exportSecrets=true` export (amendment 45's mirror label so the host and any downstream reader can tell this is not a safe-to-share copy).
  ///
  /// In en, this message translates to:
  /// **'This copy contains the secret values in plain text.'**
  String get exportWithSecretsLabel;

  /// The §D2 array-limitation info line (amendment 45's explicit obligation that the array-in-array limitation be surfaced in the export UI warning text rather than left implicit; the note is informational, always present, not an alarming banner).
  ///
  /// In en, this message translates to:
  /// **'Note: with the default whole-array merge mode, a secret stored INSIDE an array is still overwritten by a later merged import — omission cannot express \'keep my array item\'. The amendment 49 array-merge modes and the `preserveLocalSecrets` pass close this limitation.'**
  String get exportArraySecretNote;

  /// The final Export command button label (stage-4 §D2): it invokes `AisetService.exportDocument(...)` and then hands the returned text to the host-injected sink. Enabled only when the confirmation ladder (§D2 items 1-3) is satisfied and no export is in flight.
  ///
  /// In en, this message translates to:
  /// **'Export'**
  String get exportConfirmButton;

  /// The successful-outcome line of the Export panel after the host sink confirmed the copy was written (stage-4 §D2; no revision changes, IO-01 pins the read-only nature).
  ///
  /// In en, this message translates to:
  /// **'Copy written'**
  String get exportDone;

  /// The failure-outcome line of the Export panel when either the core's `exportDocument` refused with a stable code (NOT_FOUND / FORBIDDEN / SECRET_ACCESS_DENIED / PARSE_ERROR / BAD_REQUEST / COMMENT_PRESERVATION_CONFLICT) or the host sink reported its own failure (stage-4 §D2; rendered next to the stable code so the user knows exactly what stopped the copy).
  ///
  /// In en, this message translates to:
  /// **'The copy was not written'**
  String get exportRefused;

  /// The hint of the enabled Import overflow entry (slice UI-4, stage-4 §D1, amendment 40): the entry opens the import review panel; nothing is committed until the user confirms.
  ///
  /// In en, this message translates to:
  /// **'Import a JSON5 file into the saved document'**
  String get hintImport;

  /// The title of the inline Import panel (stage-4 §D1, SPEC.md amendment 12): the merged-import flow for a host-read source.
  ///
  /// In en, this message translates to:
  /// **'Import JSON5'**
  String get importTitle;

  /// The busy line of the Import panel while the host source reader is in flight (§D1 state 1; re-entry is blocked).
  ///
  /// In en, this message translates to:
  /// **'Reading the selected source…'**
  String get importReading;

  /// The busy line of the Import panel while the dry-run preview of the merged candidate runs (§D1 state 2; the preview gates on settings_validate and writes nothing).
  ///
  /// In en, this message translates to:
  /// **'Reviewing the merged result…'**
  String get importPreviewing;

  /// The §D1 scope note shown in the review: import is the amendment-49 MERGE path only; the replacement posture of amendment 12 is a separate future surface.
  ///
  /// In en, this message translates to:
  /// **'The selected file is merged into the saved document; whole-document replacement is not offered here.'**
  String get importMergeNote;

  /// The label of the optional host-provided display name of the read source (§D1: the LABEL is shown, never a path — the library stores and displays no paths).
  ///
  /// In en, this message translates to:
  /// **'Selected source'**
  String get importSourceLabel;

  /// The mode indicator of the Import review (`proposal_1.md` visual review row 3): names the command the review commits — an amendment-49 MERGE into the saved document — so a reviewer is never left to guess whether the sample is merged or the whole document replaced. Literal text because the review offers exactly one mode; a second mode is a separate surface that must extend this line rather than hide behind it.
  ///
  /// In en, this message translates to:
  /// **'Merge into the saved document'**
  String get importActionMerge;

  /// The section header of the promoted secret-preservation outcome in the Import review (`proposal_1.md` visual review row 3: the review tells WHAT HAPPENS TO LOCAL SECRETS before the raw JSON and before the commit). The line under it names the ACTIVE `preserveLocalSecrets` policy with the existing `importPreserveLabel = on/off` spelling, never a paraphrase.
  ///
  /// In en, this message translates to:
  /// **'What happens to local secrets'**
  String get importSecretsOutcome;

  /// The collapsed state of the raw-JSON label toggle in the Import review (`proposal_1.md` visual review row 3: the raw merged candidate lives under Show details, after the source, the action, the diff and the secret outcome; `proposal_1.md` 119-120 forbids icon-only controls, so the toggle always carries this text). It is a pure panel-local view toggle: it never re-runs the preview, commits anything, or resets the draft or the focus.
  ///
  /// In en, this message translates to:
  /// **'Show details'**
  String get importShowDetails;

  /// The expanded state of the raw-JSON label toggle in the Import review: the label flips to this wording while the `import-candidate-title`/`import-candidate-body` (or `import-candidate-hidden`) section is on screen, so the control names what the next tap does (`proposal_1.md` visual review row 3).
  ///
  /// In en, this message translates to:
  /// **'Hide details'**
  String get importHideDetails;

  /// The section header of the active merge flags in the Import review (§D1: preference, arrayMode, loadPreference, preserveLocalSecrets shown with their values; the values are the core enum labels, not chrome text).
  ///
  /// In en, this message translates to:
  /// **'Merge flags'**
  String get importFlagsTitle;

  /// The field label of the merge conflict preference (§D1; base = the existing document wins, update = the incoming file wins — the values come from the core's MergePreference label).
  ///
  /// In en, this message translates to:
  /// **'Conflict preference'**
  String get importPrefLabel;

  /// The field label of the array merge mode (§D1 / SPEC_.md amendment 49 §49.2; the values come from the core's ArrayMergeMode label — replace, both or object).
  ///
  /// In en, this message translates to:
  /// **'Array merge mode'**
  String get importArrayModeLabel;

  /// The field label of the import direction (§D1 / amendment 49 §49.5; loaded = the incoming file layers on the existing document, existing inverts which side is the base — the values come from the core's LoadPreference label).
  ///
  /// In en, this message translates to:
  /// **'Base document'**
  String get importLoadPrefLabel;

  /// The field label of the secret-preservation pass (§D1 / amendment 49 §49.4; the value shown is the pass state, and the confirmation line must name this combination verbatim so a user is never told secrets were preserved when the flag is off).
  ///
  /// In en, this message translates to:
  /// **'Preserve local secrets'**
  String get importPreserveLabel;

  /// The section header of the import diff preview (§D1: the core's AisetImportDiff lists added/changed/removed pointers — pointers only, never values).
  ///
  /// In en, this message translates to:
  /// **'Affected pointers'**
  String get importDiffTitle;

  /// The chip for a pointer the merge adds (§D1 diff classification).
  ///
  /// In en, this message translates to:
  /// **'added'**
  String get importDiffAdded;

  /// The chip for a pointer the merge changes (§D1 diff classification).
  ///
  /// In en, this message translates to:
  /// **'changed'**
  String get importDiffChanged;

  /// The chip for a pointer the merge removes (§D1 diff classification; a base-or-update merge normally cannot remove, but the diff shape already allows it).
  ///
  /// In en, this message translates to:
  /// **'removed'**
  String get importDiffRemoved;

  /// The honest empty line when the diff lists no pointers (§D1: e.g. re-importing the identical file still produces a valid candidate).
  ///
  /// In en, this message translates to:
  /// **'The merge changes nothing.'**
  String get importDiffEmpty;

  /// The section header of the read-only merged-candidate view (§D1 affordance (a): the SEC-01-projected candidate text the core computed, rendered the same read-only way as the raw source view; it never mutates the editor model).
  ///
  /// In en, this message translates to:
  /// **'Merged result'**
  String get importCandidateTitle;

  /// The honest line replacing the candidate view when the core's projection returns no candidate text for this principal (§D1 + SEC-01: absence is reported, never invented).
  ///
  /// In en, this message translates to:
  /// **'The merged text is not available to this principal.'**
  String get importCandidateHidden;

  /// The final Import command (§D1 states 2→3): enabled only when the preview produced a valid candidate and the principal may commit; it re-runs the identical argument set with dryRun false and the current revision pair, so the core's REVISION_CONFLICT answer is the authoritative staleness check.
  ///
  /// In en, this message translates to:
  /// **'Import and commit'**
  String get importCommitButton;

  /// The visible reason line and disabled-button hint when the actor lacks settings_write (§D1; the preview itself may still run under settings_validate).
  ///
  /// In en, this message translates to:
  /// **'This principal may not write the document, so the import cannot be committed.'**
  String get importPermissionHint;

  /// The amendment-12 STALE-review line when the commit answers REVISION_CONFLICT (§D1 state 3): the commit offer drops, the picked source text stays in the panel buffer, and only an explicit reload-and-review restarts the ladder — no automatic re-commit exists or is offered.
  ///
  /// In en, this message translates to:
  /// **'The document changed while you reviewed; nothing was overwritten. Reload and review again.'**
  String get importStaleReview;

  /// The recovery command of the stale-review state (§D1): reload through the controller and re-enter the reading/review flow with the fresh snapshot.
  ///
  /// In en, this message translates to:
  /// **'Reload & review again'**
  String get importReloadReview;

  /// The success line of the finished state (§D1 state 4): the document stored; the panel reports the write result's own application state alongside.
  ///
  /// In en, this message translates to:
  /// **'Import committed'**
  String get importDone;

  /// The honest apply-failed line of the finished state (§D1 / APP-01: 'stored + apply_failed' is a stored document whose application failed — shown with the stable code per amendment 26, never relabeled a cancelled or failed import).
  ///
  /// In en, this message translates to:
  /// **'Stored, but applying the new configuration failed'**
  String get importApplyFailed;

  /// The failure-outcome line of the Import panel when the core answered a caller error as a value (§D1 error handling: NOT_FOUND, FORBIDDEN, SECRET_ACCESS_DENIED and the read-gate refusals; rendered with the stable code, nothing was stored).
  ///
  /// In en, this message translates to:
  /// **'The import was refused'**
  String get importRefused;

  /// The on rendering of a boolean import merge flag in the review (§D1: preserveLocalSecrets on; the flag NAME is a separate chrome label).
  ///
  /// In en, this message translates to:
  /// **'on'**
  String get importValueOn;

  /// The off rendering of a boolean import merge flag in the review (§D1: preserveLocalSecrets off; the confirmation line must name the ACTIVE combination so a user is never told secrets were preserved when the flag is off).
  ///
  /// In en, this message translates to:
  /// **'off'**
  String get importValueOff;

  /// The hover/long-press hint of the enabled "Last known good" overflow entry (stage-4 §D4, slice UI-5): a live read-only query of the backup chain.
  ///
  /// In en, this message translates to:
  /// **'Show the last-known-good status for this document'**
  String get hintLkg;

  /// The title row of the inline LKG panel (stage-4 §D4, slice UI-5).
  ///
  /// In en, this message translates to:
  /// **'Last known good'**
  String get lkgTitle;

  /// The busy line of the LKG panel while the read-only loadLkg query is in flight (§D4: opening always re-queries; re-entry is blocked while it runs).
  ///
  /// In en, this message translates to:
  /// **'Consulting the backup chain…'**
  String get lkgLoading;

  /// The recovered outcome line of the LKG panel (§D4: `recovered`; the revision token and the text affordances render next to this line).
  ///
  /// In en, this message translates to:
  /// **'A valid last-known-good copy is available.'**
  String get lkgOutcomeRecovered;

  /// The §D4 honest-framing note under a recovered copy: the snapshot is the chain's current bytes validated now, not a historical promise.
  ///
  /// In en, this message translates to:
  /// **'The copy is what the chain holds now, validated against this document\'s current descriptor at read time.'**
  String get lkgRecoveredNote;

  /// The LKG panel header line repeating the document banner's evidence when the session itself started from the bootstrap fallback (`loadedFrom: lkg`; §D4: so 'you are on a recovered copy' is never only-in-a-log).
  ///
  /// In en, this message translates to:
  /// **'This session is currently showing a recovered copy, not the current file.'**
  String get lkgOnRecoveredCopy;

  /// The label of the revision-token row in the recovered outcome (§D4: the value is the adapter's hash token — values-free by construction).
  ///
  /// In en, this message translates to:
  /// **'Last-known-good revision'**
  String get lkgRevisionLabel;

  /// The §D4 acted affordance for a recovered copy: hand the recovered text to the merged-import review (§D1). Deliberately NOT a restore: the copy goes through the full import review, flags, diff and CAS commit.
  ///
  /// In en, this message translates to:
  /// **'Use the recovered copy as Import source'**
  String get lkgUseAsImport;

  /// The absent outcome line of the LKG panel (§D4: `absent` — the chain holds no slots; the adapter's detail diagnostic renders alongside. Kept distinct from allBackupsInvalid per the seam contract).
  ///
  /// In en, this message translates to:
  /// **'The backup chain has no saved copies yet.'**
  String get lkgOutcomeAbsent;

  /// The unavailable outcome line of the LKG panel (§D4: `unavailable` — the adapter declares no load_lkg capability or no seam is wired; SPEC 11 capability honesty: surfaced, never emulated).
  ///
  /// In en, this message translates to:
  /// **'This storage backend does not support last-known-good copies.'**
  String get lkgOutcomeUnavailable;

  /// The allBackupsInvalid outcome line of the LKG panel (§D4: the refusal code renders with it; the invalid bytes are never offered for viewing or restoring — LKG-01).
  ///
  /// In en, this message translates to:
  /// **'Saved copies exist, but none of them validates against the current descriptor.'**
  String get lkgOutcomeAllInvalid;

  /// The storageError outcome line of the LKG panel (§D4: the seam failed outside its contract; the carried failure code renders with it, and Retry re-issues the read).
  ///
  /// In en, this message translates to:
  /// **'The backup chain could not be consulted.'**
  String get lkgOutcomeStorageError;

  /// The §D4 honest line shown in every non-recovered outcome (and a recovered read too — the panel itself writes nothing): LKG in this slice is information plus a merge source, never a restore.
  ///
  /// In en, this message translates to:
  /// **'Nothing was changed: the current document is untouched.'**
  String get lkgCurrentUntouched;

  /// The button the storageError outcome offers (§D4: re-issue the read-only query and nothing else).
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get lkgRetry;

  /// The PRIMARY toolbar action (key `toolbar-apply`): commits the whole staged draft through the single write path of SPEC.md amendment 8 — one batch, saved by one write or not at all. The toolbar renders the staged-operation count after this label as 'Apply changes (N)', where N is the number of operations the draft holds; the count is data from the controller, never chrome text, so no ICU placeholder is introduced here. The label deliberately names the action ('changes') rather than the mechanics ('batch').
  ///
  /// In en, this message translates to:
  /// **'Apply changes'**
  String get actionApplyChanges;

  /// The SECONDARY toolbar action (key `toolbar-revert`, renamed from 'Revert'): drops the whole staged draft and leaves the stored document untouched. Deliberately quieter than the primary action so the emphasized pair reads Apply changes / Discard; the underlying command is unchanged (AisetEditorController.revert).
  ///
  /// In en, this message translates to:
  /// **'Discard'**
  String get actionDiscard;

  /// The toolbar overflow that gathers the document-level read commands — the read-only raw source view and the reread (SPEC.md amendment 14, proposal_1.md VISUAL row 1: 'put source/reload with document tools'). The label is both the overflow button's label and the heading of its inline list; the rows themselves keep naming each command.
  ///
  /// In en, this message translates to:
  /// **'Document tools'**
  String get sectionDocumentTools;

  /// The hint of the `toolbar-document` overflow command: tapping it reveals the document-level read commands (Source, Reload) that no longer share the primary command run.
  ///
  /// In en, this message translates to:
  /// **'Document tools: the raw source view and rereading the document'**
  String get hintDocumentTools;

  /// The collapsed state of the editor's global technical-details disclosure (`proposal_1.md` VISUAL row 2: 'keep technical keys/types available in details'). The key `row-key:<pointer>` of every row and the `row-type:<pointer>` chip of every row are hidden while the disclosure is collapsed, and this wording names what the next tap does because `proposal_1.md` 119-120 forbids icon-only controls. It is a pure view toggle: it never resets the staged draft or the focus, and it never hides a security, read-only or error state (see `hintTechnicalDetails`).
  ///
  /// In en, this message translates to:
  /// **'Details'**
  String get detailsTechnicalShow;

  /// The expanded state of the editor's global technical-details disclosure: the wording flips to this while `row-key:`/`row-type:` are on screen, so the control always names the action the next tap performs (`proposal_1.md` VISUAL row 2, and 119-120's no-icon-only rule).
  ///
  /// In en, this message translates to:
  /// **'Hide details'**
  String get detailsTechnicalHide;

  /// The hint the technical-details disclosure publishes to semantics (the amendment-40 rule that every control carries one). It states both halves of `proposal_1.md` VISUAL row 2's acceptance: keys and types are available in details, while the security (`chip-secret`), read-only (`chip-readonly`), required/const (`chip-required`/`chip-const`), pending (`chip-pending`) and invalid (`chip-invalid`) indicators are NEVER part of the disclosure and never hidden by collapsing it.
  ///
  /// In en, this message translates to:
  /// **'Technical details: the stored key and the type of each setting. Security, read-only, pending and error states stay visible either way.'**
  String get hintTechnicalDetails;

  /// The visible token of the copy affordance added on `proposal_ui_update1.md` §3. It is a Unicode TEXT glyph (the two-page copy mark), the same reading as `glyphCollapsed`/`glyphExpanded` and the `severityError`/`severityWarning` full-word icons: `SPEC.md` amendment 40 requires every interactive control to carry a VISIBLE LABEL plus a semantics value, and `proposal_1.md` forbids icon-only controls, so the affordance is a text glyph whose meaning the paired `copyAll` hint carries — never a color-only or Material widget-only icon. Rendered small and unobtrusive in a read-only text panel's header.
  ///
  /// In en, this message translates to:
  /// **'⧉'**
  String get glyphCopy;

  /// The accessible name and semantics label of the copy affordance (`glyphCopy`): it copies the WHOLE read-only text of the panel it sits in (raw source, raw descriptor, the Import review's raw candidate, the Doctor report). Because the glyph carries no meaning on its own, this string is the amendment-40 hint that names what the control does; it must never be shown as a bare text label replacing the glyph (`proposal_ui_update1.md` §3).
  ///
  /// In en, this message translates to:
  /// **'Copy all'**
  String get copyAll;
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
