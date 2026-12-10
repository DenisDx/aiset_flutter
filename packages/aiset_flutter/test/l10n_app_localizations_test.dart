import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:aiset_flutter/l10n/app_localizations.dart';
import 'package:flutter/material.dart' show MaterialApp;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_utils/l10n_goldens.dart';
import 'test_utils/render_fixtures.dart';

// Stage-3 slice 3e-i: the chrome text is ARB-generated
// `AppLocalizations`, not the retired interim constants
// (`SPEC_.md` amendment 40). Two things are pinned here that the
// 79 migrated tests CANNOT pin on their own:
//
//  1. the migration is TEXT-IDENTICAL —
//     every generated getter equals the golden const the
//     suite family asserts against, so a
//     changed resource fails this test instead of silently
//     rewording the UI (and the widget tests read
//     the SAME rendered text the interim file produced);
//  2. the DECISION(l10n-ancestor) mechanism — a BARE
//     `AisetEditor(controller: …)` tree has no `Localizations`
//     ancestor, so the editor injects one; a host
//     `MaterialApp` WITHOUT the chrome delegate
//     gets the delegate merged for the editor subtree
//     and keeps the HOST locale; a host that supplies its
//     own `AppLocalizations.delegate` is used verbatim.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // -- helpers (the 3b/3c/3d conventions) -----------------------------

  Future<AisetEditorController> pumpEditor(
    WidgetTester tester, {
    Principal? principal,
    AisetMemoryStorage? store,
    Widget Function(Widget editor)? wrap,
  }) async {
    tester.view.physicalSize = const Size(1200, 8000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = await openRenderController(
      principal: principal ?? Principal.demo(),
      store: store,
    );
    final editor = AisetEditor(controller: controller);
    await tester.pumpWidget(wrap?.call(editor) ?? editor);
    await tester.pump();
    return controller;
  }

  Finder key(String keyName) =>
      find.byKey(ValueKey<String>(keyName), skipOffstage: false);

  /// A `_FlatButton`/`_ChipBox` key sits ON its `Semantics`
  /// widget; the visible label is the descendant Text —
  /// exactly the reader the 3c/3d suites use.
  String buttonText(WidgetTester tester, String keyName) => tester
      .widget<Text>(
          find.descendant(of: key(keyName), matching: find.byType(Text)))
      .data!;

  /// The chrome locale a widget INSIDE the rendered tree sees —
  /// the proof that a `Localizations` scope exists below the
  /// editor (the widget layer's own lookup is
  /// private, so this reads the inherited scope directly).
  Locale? injectedLocale(WidgetTester tester) {
    final context = tester.element(key('toolbar-validate'));
    return Localizations.maybeLocaleOf(context);
  }

  // -- 1. the migration is text-identical ----------------------------------

  test('all 132 chrome resources equal the goldens the widget tests '
      'assert', () {
    final chrome = lookupAppLocalizations(const Locale('en'));
    final mismatches = <String>[
      if (chrome.leafExplicitNull != AisetEditorStrings.leafExplicitNull) 'leafExplicitNull',
      if (chrome.leafFalse != AisetEditorStrings.leafFalse) 'leafFalse',
      if (chrome.leafTrue != AisetEditorStrings.leafTrue) 'leafTrue',
      if (chrome.leafZero != AisetEditorStrings.leafZero) 'leafZero',
      if (chrome.leafEmptyString != AisetEditorStrings.leafEmptyString) 'leafEmptyString',
      if (chrome.leafAbsent != AisetEditorStrings.leafAbsent) 'leafAbsent',
      if (chrome.indicatorDefaultApplied !=
          AisetEditorStrings.indicatorDefaultApplied) 'indicatorDefaultApplied',
      if (chrome.shapeObject != AisetEditorStrings.shapeObject) 'shapeObject',
      if (chrome.shapeArray != AisetEditorStrings.shapeArray) 'shapeArray',
      if (chrome.hiddenSecretMask != AisetEditorStrings.hiddenSecretMask) 'hiddenSecretMask',
      if (chrome.indicatorRequired != AisetEditorStrings.indicatorRequired) 'indicatorRequired',
      if (chrome.indicatorReadOnly != AisetEditorStrings.indicatorReadOnly) 'indicatorReadOnly',
      if (chrome.indicatorConst != AisetEditorStrings.indicatorConst) 'indicatorConst',
      if (chrome.indicatorSecret != AisetEditorStrings.indicatorSecret) 'indicatorSecret',
      if (chrome.indicatorInvalid != AisetEditorStrings.indicatorInvalid) 'indicatorInvalid',
      if (chrome.badgePending != AisetEditorStrings.badgePending) 'badgePending',
      if (chrome.reasonSecretHidden != AisetEditorStrings.reasonSecretHidden) 'reasonSecretHidden',
      if (chrome.reasonNotEditable != AisetEditorStrings.reasonNotEditable) 'reasonNotEditable',
      if (chrome.editorHint != AisetEditorStrings.editorHint) 'editorHint',
      if (chrome.actionCommit != AisetEditorStrings.actionCommit) 'actionCommit',
      if (chrome.actionCancel != AisetEditorStrings.actionCancel) 'actionCancel',
      if (chrome.actionReveal != AisetEditorStrings.actionReveal) 'actionReveal',
      if (chrome.actionHide != AisetEditorStrings.actionHide) 'actionHide',
      if (chrome.actionAddDisabled != AisetEditorStrings.actionAddDisabled) 'actionAddDisabled',
      if (chrome.actionRemove != AisetEditorStrings.actionRemove) 'actionRemove',
      if (chrome.actionRename != AisetEditorStrings.actionRename) 'actionRename',
      if (chrome.actionMoveUp != AisetEditorStrings.actionMoveUp) 'actionMoveUp',
      if (chrome.actionMoveDown != AisetEditorStrings.actionMoveDown) 'actionMoveDown',
      if (chrome.formKeyLabel != AisetEditorStrings.formKeyLabel) 'formKeyLabel',
      if (chrome.formValueLabel != AisetEditorStrings.formValueLabel) 'formValueLabel',
      if (chrome.formNewKeyLabel != AisetEditorStrings.formNewKeyLabel) 'formNewKeyLabel',
      if (chrome.hintFormValue != AisetEditorStrings.hintFormValue) 'hintFormValue',
      if (chrome.hintFormKey != AisetEditorStrings.hintFormKey) 'hintFormKey',
      if (chrome.hintAddChild != AisetEditorStrings.hintAddChild) 'hintAddChild',
      if (chrome.hintCreate != AisetEditorStrings.hintCreate) 'hintCreate',
      if (chrome.hintRemove != AisetEditorStrings.hintRemove) 'hintRemove',
      if (chrome.hintRename != AisetEditorStrings.hintRename) 'hintRename',
      if (chrome.hintMoveUp != AisetEditorStrings.hintMoveUp) 'hintMoveUp',
      if (chrome.hintMoveDown != AisetEditorStrings.hintMoveDown) 'hintMoveDown',
      if (chrome.actionValidate != AisetEditorStrings.actionValidate) 'actionValidate',
      if (chrome.actionApply != AisetEditorStrings.actionApply) 'actionApply',
      if (chrome.actionRevert != AisetEditorStrings.actionRevert) 'actionRevert',
      if (chrome.actionReload != AisetEditorStrings.actionReload) 'actionReload',
      if (chrome.hintValidate != AisetEditorStrings.hintValidate) 'hintValidate',
      if (chrome.hintApply != AisetEditorStrings.hintApply) 'hintApply',
      if (chrome.hintRevert != AisetEditorStrings.hintRevert) 'hintRevert',
      if (chrome.hintReload != AisetEditorStrings.hintReload) 'hintReload',
      if (chrome.toolbarDirty != AisetEditorStrings.toolbarDirty) 'toolbarDirty',
      if (chrome.hintToolbarDirty != AisetEditorStrings.hintToolbarDirty) 'hintToolbarDirty',
      if (chrome.statusApplied != AisetEditorStrings.statusApplied) 'statusApplied',
      if (chrome.statusApplyFailed != AisetEditorStrings.statusApplyFailed) 'statusApplyFailed',
      if (chrome.statusUncertain != AisetEditorStrings.statusUncertain) 'statusUncertain',
      if (chrome.statusConflict != AisetEditorStrings.statusConflict) 'statusConflict',
      if (chrome.statusRefused != AisetEditorStrings.statusRefused) 'statusRefused',
      if (chrome.statusReloadFailed != AisetEditorStrings.statusReloadFailed) 'statusReloadFailed',
      if (chrome.draftTitle != AisetEditorStrings.draftTitle) 'draftTitle',
      if (chrome.hintDraftToggle != AisetEditorStrings.hintDraftToggle) 'hintDraftToggle',
      if (chrome.draftClear != AisetEditorStrings.draftClear) 'draftClear',
      if (chrome.hintDraftClear != AisetEditorStrings.hintDraftClear) 'hintDraftClear',
      if (chrome.draftRemove != AisetEditorStrings.draftRemove) 'draftRemove',
      if (chrome.hintDraftRemove != AisetEditorStrings.hintDraftRemove) 'hintDraftRemove',
      if (chrome.opSet != AisetEditorStrings.opSet) 'opSet',
      if (chrome.opAdd != AisetEditorStrings.opAdd) 'opAdd',
      if (chrome.opRemove != AisetEditorStrings.opRemove) 'opRemove',
      if (chrome.opMove != AisetEditorStrings.opMove) 'opMove',
      if (chrome.opRename != AisetEditorStrings.opRename) 'opRename',
      if (chrome.opDrop != AisetEditorStrings.opDrop) 'opDrop',
      if (chrome.conflictTitle != AisetEditorStrings.conflictTitle) 'conflictTitle',
      if (chrome.conflictStoredLabel !=
          AisetEditorStrings.conflictStoredLabel) 'conflictStoredLabel',
      if (chrome.conflictEditorLabel !=
          AisetEditorStrings.conflictEditorLabel) 'conflictEditorLabel',
      if (chrome.actionAdopt != AisetEditorStrings.actionAdopt) 'actionAdopt',
      if (chrome.hintAdopt != AisetEditorStrings.hintAdopt) 'hintAdopt',
      if (chrome.actionKeepStaged != AisetEditorStrings.actionKeepStaged) 'actionKeepStaged',
      if (chrome.hintKeepStaged != AisetEditorStrings.hintKeepStaged) 'hintKeepStaged',
      if (chrome.labelRoot != AisetEditorStrings.labelRoot) 'labelRoot',
      if (chrome.statusLoading != AisetEditorStrings.statusLoading) 'statusLoading',
      if (chrome.glyphCollapsed != AisetEditorStrings.glyphCollapsed) 'glyphCollapsed',
      if (chrome.glyphExpanded != AisetEditorStrings.glyphExpanded) 'glyphExpanded',
      if (chrome.typeString != AisetEditorStrings.typeString) 'typeString',
      if (chrome.typeInt != AisetEditorStrings.typeInt) 'typeInt',
      if (chrome.typeNumber != AisetEditorStrings.typeNumber) 'typeNumber',
      if (chrome.typeBool != AisetEditorStrings.typeBool) 'typeBool',
      if (chrome.typeEnum != AisetEditorStrings.typeEnum) 'typeEnum',
      if (chrome.typeTemplate != AisetEditorStrings.typeTemplate) 'typeTemplate',
      if (chrome.typeObject != AisetEditorStrings.typeObject) 'typeObject',
      if (chrome.typeArray != AisetEditorStrings.typeArray) 'typeArray',
      if (chrome.typeUnion != AisetEditorStrings.typeUnion) 'typeUnion',
      if (chrome.typeAny != AisetEditorStrings.typeAny) 'typeAny',
      if (chrome.typeNull != AisetEditorStrings.typeNull) 'typeNull',
      if (chrome.typeUnknown != AisetEditorStrings.typeUnknown) 'typeUnknown',
      if (chrome.searchHint != AisetEditorStrings.searchHint) 'searchHint',
      if (chrome.actionSearchClear != AisetEditorStrings.actionSearchClear) 'actionSearchClear',
      if (chrome.hintSearchClear != AisetEditorStrings.hintSearchClear) 'hintSearchClear',
      if (chrome.searchResultsTitle != AisetEditorStrings.searchResultsTitle) 'searchResultsTitle',
      if (chrome.hintSearchResultsToggle !=
          AisetEditorStrings.hintSearchResultsToggle) 'hintSearchResultsToggle',
      if (chrome.searchNoResults != AisetEditorStrings.searchNoResults) 'searchNoResults',
      if (chrome.hintSearchResultReveal !=
          AisetEditorStrings.hintSearchResultReveal) 'hintSearchResultReveal',
      if (chrome.hintSearchResultRow !=
          AisetEditorStrings.hintSearchResultRow) 'hintSearchResultRow',
      if (chrome.matchOnKey != AisetEditorStrings.matchOnKey) 'matchOnKey',
      if (chrome.matchOnPath != AisetEditorStrings.matchOnPath) 'matchOnPath',
      if (chrome.matchOnTitle != AisetEditorStrings.matchOnTitle) 'matchOnTitle',
      if (chrome.matchOnDescription != AisetEditorStrings.matchOnDescription) 'matchOnDescription',
      if (chrome.matchOnValue != AisetEditorStrings.matchOnValue) 'matchOnValue',
      if (chrome.revealNotVisible != AisetEditorStrings.revealNotVisible) 'revealNotVisible',
      if (chrome.revealReasonWithheld !=
          AisetEditorStrings.revealReasonWithheld) 'revealReasonWithheld',
      if (chrome.revealReasonAbsent != AisetEditorStrings.revealReasonAbsent) 'revealReasonAbsent',
      if (chrome.revealReasonUndeclared !=
          AisetEditorStrings.revealReasonUndeclared) 'revealReasonUndeclared',
      if (chrome.revealReasonNoSnapshot !=
          AisetEditorStrings.revealReasonNoSnapshot) 'revealReasonNoSnapshot',
      if (chrome.revealReasonUnknown !=
          AisetEditorStrings.revealReasonUnknown) 'revealReasonUnknown',
      if (chrome.diagnosticsTitle != AisetEditorStrings.diagnosticsTitle) 'diagnosticsTitle',
      if (chrome.diagnosticsOriginDocument !=
          AisetEditorStrings.diagnosticsOriginDocument) 'diagnosticsOriginDocument',
      if (chrome.diagnosticsOriginDraft !=
          AisetEditorStrings.diagnosticsOriginDraft) 'diagnosticsOriginDraft',
      if (chrome.diagnosticsOriginApply !=
          AisetEditorStrings.diagnosticsOriginApply) 'diagnosticsOriginApply',
      if (chrome.hintDiagnosticsToggle !=
          AisetEditorStrings.hintDiagnosticsToggle) 'hintDiagnosticsToggle',
      if (chrome.hintIssueReveal != AisetEditorStrings.hintIssueReveal) 'hintIssueReveal',
      if (chrome.severityError != AisetEditorStrings.severityError) 'severityError',
      if (chrome.severityWarning != AisetEditorStrings.severityWarning) 'severityWarning',
      if (chrome.issuePositionLabel != AisetEditorStrings.issuePositionLabel) 'issuePositionLabel',
      if (chrome.issuePositionHidden !=
          AisetEditorStrings.issuePositionHidden) 'issuePositionHidden',
      if (chrome.hintConflictChip != AisetEditorStrings.hintConflictChip) 'hintConflictChip',
      if (chrome.statusValidationStale !=
          AisetEditorStrings.statusValidationStale) 'statusValidationStale',
      if (chrome.statusLoadedFrom != AisetEditorStrings.statusLoadedFrom) 'statusLoadedFrom',
      if (chrome.noteLoadedFromEmpty !=
          AisetEditorStrings.noteLoadedFromEmpty) 'noteLoadedFromEmpty',
      if (chrome.noteLoadedFromLkg != AisetEditorStrings.noteLoadedFromLkg) 'noteLoadedFromLkg',
      if (chrome.noteLoadedFromInvalid !=
          AisetEditorStrings.noteLoadedFromInvalid) 'noteLoadedFromInvalid',
      if (chrome.noteLoadedFromAdapter !=
          AisetEditorStrings.noteLoadedFromAdapter) 'noteLoadedFromAdapter',
      // Slice 4d: the raw source view (`SPEC.md` amendment 14).
      if (chrome.actionShowSource != AisetEditorStrings.actionShowSource)
        'actionShowSource',
      if (chrome.hintSourceToggle != AisetEditorStrings.hintSourceToggle)
        'hintSourceToggle',
      if (chrome.titleSourceSection != AisetEditorStrings.titleSourceSection)
        'titleSourceSection',
      if (chrome.titleDescriptorSection !=
          AisetEditorStrings.titleDescriptorSection) 'titleDescriptorSection',
      if (chrome.hintDescriptorToggle !=
          AisetEditorStrings.hintDescriptorToggle) 'hintDescriptorToggle',
      if (chrome.statusSourceHidden != AisetEditorStrings.statusSourceHidden)
        'statusSourceHidden',
    ];
    // ONE entry per diverged key: every failing key name
    // prints, not just the first value pair.
    expect(mismatches, isEmpty);
    });

  // -- 2. the bare (no-MaterialApp) path resolves through the
  //        injected Localizations ------------------------------------------

  testWidgets('a bare tree has NO Localizations ancestor above the editor and '
      'still renders the chrome through AppLocalizations',
      (tester) async {
    final controller = await pumpEditor(tester);
    expect(tester.takeException(), isNull);

    // The premise: nothing above AisetEditor localizes anything.
    final editorContext = tester.element(find.byType(AisetEditor));
    expect(Localizations.maybeLocaleOf(editorContext), isNull,
        reason: 'the host supplied no scope at all');
    expect(AppLocalizations.of(editorContext), isNull,
        reason: 'and certainly no chrome delegate');

    // Inside the rendered subtree the editor's injected scope answers,
    // resolved to the template locale for a platform-English test
    // environment.
    expect(injectedLocale(tester), isNotNull,
        reason: 'the editor injected a Localizations scope');
    expect(AppLocalizations.of(tester.element(key('toolbar-validate'))),
        isNotNull);

    // The representative toolbar label, straight from the resource.
    expect(buttonText(tester, 'toolbar-validate'),
        lookupAppLocalizations(const Locale('en')).actionValidate);
    expect(buttonText(tester, 'toolbar-validate'), 'Validate');
    // `proposal_1.md` VISUAL row 1: the primary action's label is
    // the ARB `actionApplyChanges` plus the STAGED COUNT
    // (data, not chrome), so a clean draft reads "(0)".
    expect(buttonText(tester, 'toolbar-apply'), 'Apply changes (0)');
    expect(buttonText(tester, 'toolbar-revert'), 'Discard');
    expect(controller.isDisposed, isFalse);
  });

  testWidgets('the injected scope settles on the FIRST frame (the chrome '
      'delegate loads synchronously)', (tester) async {
    tester.view.physicalSize = const Size(1200, 8000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = await openRenderController();
    // No settling pump at all: the label is there on frame one.
    await tester.pumpWidget(AisetEditor(controller: controller));
    // ui-r2b (`proposal_ui_update1.md` §7): the first-frame
    // claim is the same, and it is now made about EVERY control
    // of the six-control command run, because §7 rebuilt that
    // row and the two labels this case used to read
    // (`toolbar-document`, and `toolbar-reload`
    // as a menu entry one tap deep) are gone with it.
    const firstFrame = <String, String>{
      'toolbar-validate': AisetEditorStrings.actionValidate,
      'toolbar-apply': AisetEditorStrings.actionApplyChanges,
      'toolbar-revert': AisetEditorStrings.actionDiscard,
      'toolbar-reload': AisetEditorStrings.actionReload,
      'details-technical-toggle': AisetEditorStrings.detailsTechnicalShow,
      'toolbar-tools': AisetEditorStrings.actionOperations,
    };
    firstFrame.forEach((String keyName, String label) {
      expect(key(keyName), findsOneWidget,
          reason: '$keyName is a control of §7\'s command run and must be '
              'mounted on frame one');
      // `Apply changes` is the bare ARB label; the toolbar
      // appends the staged count to it, so this is a prefix read.
      expect(buttonText(tester, keyName), startsWith(label),
          reason: '$keyName paints its ARB resource on the FIRST '
              'frame: the injected chrome delegate resolves '
              'synchronously');
    });
    expect(tester.takeException(), isNull);
    // §6/R4: Reload is a PRIMARY control, so its label needs no
    // overflow press any more — reading it above IS the
    // assertion that it is one press closer than the retired
    // document-tools entry was. The overflow itself is
    // a button whose CONTENT only exists while it is open.
    expect(buttonText(tester, 'toolbar-reload'), 'Reload',
        reason: 'the exact label, unpumped, on the top level');
    expect(key('toolbar-document'), findsNothing,
        reason: 'the inline document-tools overflow is retired (§7)');
    expect(key('toolbar-operations'), findsNothing,
        reason: 'the inline operations overflow is retired '
            '(§7)');
    expect(tester.takeException(), isNull);
  });

  // -- 3. a host scope without the chrome delegate ---------------------

  testWidgets('a plain MaterialApp host gets the chrome delegate merged for '
      'the editor subtree and keeps the HOST locale', (tester) async {
    const hostLocale = Locale('de');
    await pumpEditor(
      tester,
      wrap: (editor) => Directionality(
        textDirection: TextDirection.ltr,
        child: Localizations(
          locale: hostLocale,
          delegates: const <LocalizationsDelegate<dynamic>>[
            DefaultWidgetsLocalizations.delegate,
          ],
          child: editor,
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    final inner = tester.element(key('toolbar-validate'));
    expect(Localizations.maybeLocaleOf(inner), hostLocale,
        reason: 'the override keeps the host locale (amendment 20 step 1)');
    expect(AppLocalizations.of(inner), isNotNull,
        reason: 'the editor merged only its own (locale-claiming, '
            'clamping) chrome delegate in');
    expect(AppLocalizations.of(inner)!.localeName, 'en',
        reason: 'the clamped delegate answers with the en template for the '
            'unshipped host locale without throwing (stage 5 reports '
            'the fallback per amendment 40)');
    expect(buttonText(tester, 'toolbar-validate'), 'Validate');
  });

  testWidgets('a MaterialApp host that supplies the chrome delegate is used '
      'verbatim: the editor injects no second scope', (tester) async {
    await pumpEditor(
      tester,
      wrap: (editor) => MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates:
            const <LocalizationsDelegate<dynamic>>[AppLocalizations.delegate],
        supportedLocales: AppLocalizations.supportedLocales,
        home: editor,
      ),
    );
    expect(tester.takeException(), isNull);
    final editorContext = tester.element(find.byType(AisetEditor));
    expect(AppLocalizations.of(editorContext), isNotNull,
        reason: 'the host scope already carries the chrome, so the editor '
            'injects nothing even above itself');
    expect(buttonText(tester, 'toolbar-validate'), 'Validate');
    // No SECOND scope was injected: the chrome the toolbar
    // reads IS the host's own instance, identity included.
    final inner = tester.element(key('toolbar-validate'));
    expect(AppLocalizations.of(inner),
        same(AppLocalizations.of(editorContext)));
  });

  // -- 4. the bare tree with an unshipped platform locale --

  testWidgets('a bare tree with an unshipped platform locale still renders '
      'the en template (the injected scope clamps, never throws)',
      (tester) async {
    final previous = tester.platformDispatcher.locales;
    tester.platformDispatcher.localesTestValue =
        const <Locale>[Locale('de'), Locale('fr')];
    addTearDown(() =>
        tester.platformDispatcher.localesTestValue = previous);
    final controller = await pumpEditor(tester);
    expect(tester.takeException(), isNull);
    expect(buttonText(tester, 'toolbar-validate'), 'Validate');
    expect(controller.isDisposed, isFalse);
    // The injected scope resolved the CLAMPED platform locale.
    final inner = tester.element(key('toolbar-validate'));
    expect(Localizations.maybeLocaleOf(inner), const Locale('en'),
        reason: 'the platform de/fr resolve to the shipped en '
            'template through _clampToShipped');
  });
}
