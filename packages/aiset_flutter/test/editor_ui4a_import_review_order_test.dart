import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:aiset_flutter/src/widgets/aiset_host_basics.dart'
    show ensureHostBasics;
import 'package:aiset_flutter/src/widgets/import_panel.dart';
import 'package:aiset_flutter/src/widgets/theme_resolve.dart' show AisetPaint;
import 'package:flutter/material.dart' show Brightness, Theme, ThemeData;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_utils/l10n_goldens.dart';
import 'test_utils/render_fixtures.dart';
import 'test_utils/tools_menu.dart';

// `proposal_1.md` VISUAL row 3, SECOND HALF (library Import panel):
// "Start import review with the source, what will change and what happens to
// local secrets; keep merge options near their labels, with raw JSON under
// **Show details**. Before committing, a reviewer must still see the active
// array/secret policy and distinguish the sample import from a replacement."
// Plus the shared row-3 constraint (119-121): "changing density or
// opening details must NOT reset the draft or focus", verified "in
// light/dark and at increased text scale" with the host's existing theme and
// NO icon-only controls.
//
// Conventions copied from `editor_ui4a_import_test.dart` (the same suite
// family): the panel is pumped directly under `ensureHostBasics`
// (amendment 16's bare production scaffold), the amendment-14
// `register → load → controller` fixture, the 6-pump `settle`, the
// `Semantics`-key reads, and idiom UI4A-F3 (a `const SizedBox()` pump
// between two panels in ONE test so each starts with a fresh `State`).
//
// WHAT THIS FILE PINS, and how a vacuous pass is impossible:
//  * V1 reads the PAINTED VERTICAL ORDER through each row's
//    `getTopLeft().dy` — a strict ascending chain — and pins the new
//    merge-mode indicator, the promoted secret-policy section, and the
//    candidate's default-COLLAPSED absence (title AND body AND
//    hidden line).
//  * V2 pins the labeled toggle's flip ("Show details" ⇄ "Hide details"),
//    the reveal/hide of `import-candidate-body`, and that the REVEALED state
//    survives a later review cycle (it is view state, not review state).
//  * V3 is the acceptance-critical NON-RESET proof: a staged editor
//    DRAFT (count + `draftEpoch`), the settled preview (no `import-previewing`
//    busy line EVER appears around the toggle), and the SEARCH
//    FIELD'S REAL FOCUS and buffer all survive an open+close+open of
//    Show details, in the FULL editor. A variant of the toggle that
//    re-derived the review (or reloaded the editor) would flash the busy
//    line and/or move `draftEpoch`/drop focus — see the anti-vacuity
//    note in the task report.
//  * V4 is the light/dark + 2× text-scale readability smoke: every line of
//    the review still resolves through `AisetPaint`'s theme
//    TOKENS (the dark scheme's `onSurface`), renders at `TextScaler.linear(2)`
//    with zero exceptions, and the toggle remains a REAL TEXT control.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Finder key(String keyName) =>
      find.byKey(ValueKey<String>(keyName), skipOffstage: false);

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
    }
  }

  String textOf(WidgetTester tester, String keyName) =>
      tester.widget<Text>(key(keyName)).data!;

  String textUnder(WidgetTester tester, String keyName) => tester
      .widget<Text>(
          find.descendant(of: key(keyName), matching: find.byType(Text)))
      .data!;

  /// The painted vertical position of a keyed row (row 3's ORDER read).
  double dy(WidgetTester tester, String keyName) =>
      tester.getTopLeft(key(keyName)).dy;

  String candidateText(WidgetTester tester) =>
      tester.widget<EditableText>(key('import-candidate-body')).controller.text;

  /// The fixture document + a value for the declared-but-absent `extra`,
  /// exactly the UI-4a suite's `docWith`: under `preference: update` the
  /// merge decides `/extra` and answers a REAL diff row, which the
  /// order test needs.
  String docWith(String extraValue) => kSixLeafDocument.replaceFirst(
      'profiles: { p1: 2 },', 'extra: "$extraValue",\n  profiles: { p1: 2 },');

  Future<AisetEditorController> controllerFor(String document) async {
    final store = AisetMemoryStorage(initialText: document);
    final service = AisetService()
      ..register(AisetDocumentRegistration(
        documentId: 'cfg',
        storage: store,
        descriptorSource: kRenderDescriptor,
      ));
    return AisetEditorController(
      service: service,
      documentId: 'cfg',
      principal: Principal.demo(),
      snapshot: await service.load('cfg', principal: Principal.demo()),
    );
  }

  Future<void> pumpPanel(WidgetTester tester, Widget panel) async {
    tester.view.physicalSize = const Size(1200, 8000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    // Idiom UI4A-F3: dispose a panel pumped earlier in the SAME test so
    // each pump re-runs `initState`.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(panel);
    await tester.pump();
  }

  /// Mounts the panel over [controller] with a fake reader answering
  /// `incoming.json5` and settles to a settled preview.
  Future<void> openImport(
    WidgetTester tester,
    AisetEditorController controller, {
    required String text,
    String? displayName = 'incoming.json5',
    Widget Function(Widget panel)? hostWrap,
  }) async {
    final panel = ImportPanel(
      controller: controller,
      reader: () async =>
          AisetImportSourceResult(text: text, displayName: displayName),
      onClose: () {},
    );
    await pumpPanel(
        tester, hostWrap?.call(ensureHostBasics(panel)) ?? ensureHostBasics(panel));
    await settle(tester);
    expect(key('import-panel'), findsOneWidget,
        reason: 'precondition: the review body is rendered');
    expect(key('import-previewing'), findsNothing,
        reason: 'precondition: the dry-run preview has settled');
  }

  Future<void> tapToggle(WidgetTester tester, {bool drain = true}) async {
    await tester.ensureVisible(key('import-show-details-toggle'));
    await tester.tap(key('import-show-details-toggle'), warnIfMissed: false);
    if (drain) await settle(tester);
  }

  group('the Import review body order (proposal_1.md row 3)', () {
    testWidgets('UI4a-V1: the settled review paints source → merge-action → '
        'diff → secret policy → options beside their labels → collapsed raw '
        'JSON → active array/secret recap → commit, in THAT vertical order, '
        'and the raw candidate section (title, body, hidden line) is ABSENT '
        'until the labeled toggle reveals it', (tester) async {
      final controller = await controllerFor(docWith('old'));
      await openImport(tester, controller, text: docWith('new'));

      // A real diff row to order: `update` decides `/extra` (§49.5 default is
      // `base`, whose diff is empty; the flip is the suite's own
      // UI4a-02 behavior).
      await tester.ensureVisible(key('import-flag-chip-preference-update'));
      await tester.tap(key('import-flag-chip-preference-update'),
          warnIfMissed: false);
      await settle(tester);
      expect(key('import-diff-row-0'), findsOneWidget,
          reason: 'fixture: the review under test carries a real diff row');

      // -- the ROW 3 ORDER, read as a strict ascending
      // dy chain over the PAINTED rows.
      final order = <String, double>{
        'import-source': dy(tester, 'import-source'),
        'import-action-merge': dy(tester, 'import-action-merge'),
        'import-merge-note': dy(tester, 'import-merge-note'),
        'import-diff-title': dy(tester, 'import-diff-title'),
        'import-diff-row-0': dy(tester, 'import-diff-row-0'),
        'import-secrets-title': dy(tester, 'import-secrets-title'),
        'import-secrets-outcome': dy(tester, 'import-secrets-outcome'),
        'import-flag-preference': dy(tester, 'import-flag-preference'),
        'import-flag-arrayMode': dy(tester, 'import-flag-arrayMode'),
        'import-flag-loadPreference': dy(tester, 'import-flag-loadPreference'),
        'import-flag-preserve': dy(tester, 'import-flag-preserve'),
        'import-show-details-toggle': dy(tester, 'import-show-details-toggle'),
        'import-confirm': dy(tester, 'import-confirm'),
        'import-commit-button': dy(tester, 'import-commit-button'),
      };
      final names = order.keys.toList();
      for (var i = 1; i < names.length; i++) {
        expect(order[names[i]]!, greaterThan(order[names[i - 1]]!),
            reason: 'row 3 order: ${names[i]} must paint BELOW '
                '${names[i - 1]}, got ${order[names[i]]} vs '
                '${order[names[i - 1]]}');
      }

      // -- the NEW merge-mode indicator (distinguish the merge from a
      // replacement) and the fixed scope sentence beside it.
      expect(textOf(tester, 'import-action-merge'),
          AisetEditorStrings.importActionMerge,
          reason: 'the mode line names the action: a MERGE, not a replacement');
      expect(textOf(tester, 'import-merge-note'),
          AisetEditorStrings.importMergeNote,
          reason: 'the §D1 scope sentence stays, directly under the action');

      // -- the promoted secret half, in the §49.4 VERBATIM spelling
      // (`label = on/off`), readable BEFORE the raw blob.
      expect(textUnder(tester, 'import-secrets-title'),
          AisetEditorStrings.importSecretsOutcome);
      expect(textOf(tester, 'import-secrets-outcome'),
          '${AisetEditorStrings.importPreserveLabel} = '
          '${AisetEditorStrings.importValueOff}',
          reason: 'the secret policy states the ACTIVE flag verbatim (§49.4), '
              'not a paraphrase');

      // -- options near their labels: each flag row is ONE Row whose first
      // cell is the label (structurally met; pinned geometrically).
      for (final field in const [
        'preference',
        'arrayMode',
        'loadPreference',
        'preserve'
      ]) {
        expect(dy(tester, 'import-flag-label-$field'),
            closeTo(dy(tester, 'import-flag-$field'), 12),
            reason: 'the label of `$field` shares its row: it is '
                'not a section far from its chips (row 3’s complaint)');
      }

      // -- the raw JSON is COLLAPSED behind the labeled toggle: neither the
      // section head nor either body rendering exists before the reveal.
      expect(key('import-candidate-title'), findsNothing);
      expect(key('import-candidate-body'), findsNothing);
      expect(key('import-candidate-hidden'), findsNothing);
      expect(textUnder(tester, 'import-show-details-toggle'),
          AisetEditorStrings.importShowDetails,
          reason: 'the control is REAL TEXT (row 119-120: no icon-only '
              'controls) naming what the tap does');
      expect(tester.widget<Semantics>(key('import-show-details-toggle')).properties.button,
          isTrue,
          reason: 'the toggle is an announced button, not bare text');

      // -- the §49.4 active array/secret recap stays VISIBLE immediately
      // before the commit command (the row-3 acceptance half).
      expect(
          textUnder(tester, 'import-confirm'),
          '${AisetEditorStrings.importArrayModeLabel} = '
          '${ArrayMergeMode.replace.label}; '
          '${AisetEditorStrings.importPreserveLabel} = '
          '${AisetEditorStrings.importValueOff}',
          reason: 'the recap right before commit names the exact active '
              'pair (§49.4; UI4a-01 keeps its own copy of this pin)');

      // -- revealing puts the candidate section back, ABOVE the recap: the
      // toggle only shows/hides, it never re-derives the review.
      await tapToggle(tester);
      expect(textUnder(tester, 'import-candidate-title'),
          AisetEditorStrings.importCandidateTitle);
      expect(key('import-candidate-hidden'), findsNothing,
          reason: 'a fully permitted demo actor gets the text back');
      expect(candidateText(tester), isNotEmpty);
      expect(dy(tester, 'import-show-details-toggle'),
          lessThan(dy(tester, 'import-candidate-title')),
          reason: 'the revealed section renders under its toggle');
      expect(dy(tester, 'import-candidate-title'),
          lessThan(dy(tester, 'import-confirm')),
          reason: 'and stays above the recap + commit, preserving the tail order');
      expect(tester.takeException(), isNull);
    });

    testWidgets('UI4a-V2: the toggle flips its own label '
        '(“Show details” ⇄ “Hide details”), reveals then hides '
        '`import-candidate-body`, and a revealed section survives a later flag '
        're-preview — the toggle is view state, not review state',
        (tester) async {
      final controller = await controllerFor(docWith('old'));
      await openImport(tester, controller, text: docWith('new'));

      // Open: the raw JSON appears and the label flips.
      await tapToggle(tester);
      expect(key('import-candidate-body'), findsOneWidget);
      expect(textUnder(tester, 'import-show-details-toggle'),
          AisetEditorStrings.importHideDetails,
          reason: 'the control names what the NEXT tap does');

      // Close: it disappears again, label back.
      await tapToggle(tester);
      expect(key('import-candidate-body'), findsNothing,
          reason: 'hiding removes the candidate subtree, not just its paint');
      expect(textUnder(tester, 'import-show-details-toggle'),
          AisetEditorStrings.importShowDetails);

      // A flag change is the ONLY thing that re-runs the preview (UI4a-02’s
      // pinned rule). It re-derives the CONTENT while the revealed
      // STATE survives: after the settle the body is back on screen,
      // carrying the NEW flag set’s bytes, with the label still “Hide details”.
      await tapToggle(tester);
      final before = candidateText(tester);
      await tester.ensureVisible(key('import-flag-chip-preference-update'));
      await tester.tap(key('import-flag-chip-preference-update'),
          warnIfMissed: false);
      await settle(tester);
      expect(textUnder(tester, 'import-show-details-toggle'),
          AisetEditorStrings.importHideDetails,
          reason: 'the re-preview did not silently collapse the section back');
      expect(key('import-candidate-body'), findsOneWidget);
      expect(candidateText(tester), isNot(before),
          reason: 'anti-vacuity for the re-preview itself: the bytes are the '
              'new flag set’s (UI4a-02’s base→update switch)');
      expect(candidateText(tester), contains('"new"'),
          reason: 'the update-preference candidate carries the incoming value');
      expect(tester.takeException(), isNull);
    });

    testWidgets('UI4a-V3 (acceptance-critical): toggling Show details '
        'open+close+open resets NOTHING — the staged editor draft (count + '
        'draftEpoch), the settled review (no busy line ever appears around the '
        'toggle) and the search field’s REAL FOCUS and buffer all survive, in '
        'the full editor (proposal_1.md 119-121)', (tester) async {
      // The FULL editor, exactly the 4f-04 shape: the review is opened
      // through the real overflow so the search field and the panel
      // coexist and the draft/focus claim is tested where a reset
      // could actually hurt.
      //
      // `ui-r4b` (ruling `UIR4-F1`) DERIVATION of the host shape, and
      // NO assertion is changed: the review "coexists" with the
      // search field IS §2 path 3, the inline one, and the panel
      // is inline only when the presentation resolves to
      // `AisetChromeMode.inline`. `AisetEditor` installs its own host
      // basics (`ensureHostBasics` in its own `build`), and
      // the seam reads its mode from the OWNER's context, which sits
      // ABOVE that theatre. A SECOND, outer `ensureHostBasics` — the one this
      // case had, redundant against the editor's own — puts a theatre
      // ABOVE the owner, so the mode becomes `overlayFloat` and the panel is a
      // MODAL surface: the r2b-c keyboard wall then legitimately takes the
      // focus away from the field behind the barrier, which is §20
      // modality, not a reset. Measured, both shapes, in a probe:
      // outer wrap → `chrome-panel:operations-import`=1, focus=false;
      // no wrap → `panel-title`=1, focus=true.
      // Dropping the redundant outer wrapper therefore restores THIS
      // case's own subject (the inline panel) with its
      // assertions byte-identical. The floating counterpart of the
      // same claim — a Show-details toggle inside a floating surface resets
      // neither the review nor the draft, and holds the keyboard
      // behind its own wall — is pinned positively in
      // `editor_r4b_seam_panels_test.dart` (R4B-FLOAT-04), so nothing
      // about this round is asserted less than before.
      tester.view.physicalSize = const Size(1200, 8000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final controller = await controllerFor(docWith('old'));
      await tester.pumpWidget(AisetEditor(
        controller: controller,
        importReader: () async => AisetImportSourceResult(
            text: docWith('new'), displayName: 'incoming.json5'),
      ));
      await settle(tester);

      // The user is mid-edit ELSEWHERE: a staged draft on the
      // controller and focus + a half-typed query in the search field.
      await controller.stageOperation(const AisetOperation(
        kind: AisetOperationKind.set,
        path: '/voice',
        valueText: '"drafted"',
      ));
      final stagedBefore = controller.stagedOperations.length;
      final epochBefore = controller.draftEpoch;
      expect(stagedBefore, 1, reason: 'fixture: one operation is staged');

      await tester.tap(key('search-field'));
      await tester.pump();
      await tester.enterText(key('search-field'), 'vol');
      await settle(tester);
      final search = tester.widget<EditableText>(key('search-field'));
      final searchController = search.controller;
      expect(search.focusNode.hasFocus, isTrue,
          reason: 'precondition: the search field holds real focus before the '
              'panel even opens');
      expect(searchController.text, 'vol');

      // Open the §D1 review through the real overflow — since
      // ui-r2b (`proposal_ui_update1.md` §7) that is the ONE
      // `toolbar-tools` menu, and its entry is addressed by its painted
      // label rather than by the retired inline key.
      await ToolsMenu.openAndTap(tester, 'operations-import');
      await settle(tester);
      expect(key('import-panel'), findsOneWidget,
          reason: 'precondition: the review is open');
      expect(key('import-previewing'), findsNothing,
          reason: 'precondition: the preview has settled');

      // Refocus the search field (the review does not steal it; the
      // explicit refocus only makes the precondition observable).
      await tester.tap(key('search-field'));
      await tester.pump();
      expect(search.focusNode.hasFocus, isTrue,
          reason: 'precondition: focus is on the search field at the moment of '
              'the first toggle tap');

      // -- toggle OPEN. Checked IMMEDIATELY after the tap and
      // again after the drain: a toggle variant that re-derived the review
      // would have to drop `_preview` first, which paints
      // `import-previewing` — that line appearing IS the catch.
      await tapToggle(tester, drain: false);
      expect(key('import-previewing'), findsNothing,
          reason: 'the first reveal starts no re-preview');
      await settle(tester);
      expect(key('import-candidate-body'), findsOneWidget);
      final revealed = candidateText(tester);

      // -- toggle CLOSE, then OPEN again.
      await tapToggle(tester, drain: false);
      expect(key('import-previewing'), findsNothing,
          reason: 'hiding starts no re-preview either');
      await settle(tester);
      expect(key('import-candidate-body'), findsNothing);
      await tapToggle(tester, drain: false);
      expect(key('import-previewing'), findsNothing,
          reason: 're-revealing starts no re-preview (a rebuild-from-scratch '
              'variant would have to null the preview first)');
      await settle(tester);
      expect(candidateText(tester), revealed,
          reason: 'the re-revealed raw JSON is the SAME settled review’s '
              'bytes — the preview object survived, untouched');

      // -- THE DRAFT SURVIVED: the staged batch and its epoch are
      // byte-for-byte what they were (a reset/reload variant moves the
      // epoch or drops the batch).
      expect(controller.stagedOperations.length, stagedBefore,
          reason: 'row 3 (119-121): opening details must NOT reset the draft');
      expect(controller.draftEpoch, epochBefore,
          reason: 'and the draft was not even notified away — the '
              'epoch is unmoved');
      expect(
          controller.stagedOperations.first.valueText, '"drafted"',
          reason: 'the staged operation itself is still the one '
              'the user made');

      // -- THE FOCUS SURVIVED, with the buffer.
      expect(search.focusNode.hasFocus, isTrue,
          reason: 'row 3 (119-121): the toggle must not move/lose focus');
      expect(search.controller.text, 'vol',
          reason: 'and the half-typed query is still in the field');
      expect(key('import-commit-button'), findsOneWidget,
          reason: 'the review itself is still on screen and committable — the '
              'toggle did not dismiss or supersede it');
      expect(tester.takeException(), isNull);
      controller.dispose();
    });

    testWidgets('UI4a-V4: under a HOST DARK theme at 2× text scale the '
        'review renders with zero exceptions, its lines resolve through '
        'the theme TOKENS (the dark scheme’s onSurface — no hard-coded '
        'palette), and Show details remains a real-text control that reveals '
        'the candidate', (tester) async {
      final dark = ThemeData(brightness: Brightness.dark);
      final controller = await controllerFor(docWith('old'));
      await openImport(
        tester,
        controller,
        text: docWith('new'),
        hostWrap: (panel) => Theme(
          data: dark,
          child: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2.0)),
            child: panel,
          ),
        ),
      );

      final paint = AisetPaint.of(tester.element(key('import-panel')));
      expect(paint.scheme.brightness, Brightness.dark,
          reason: 'precondition: the host theme — not the fallback — is '
              'what the panel resolves');
      expect(AisetTheme.of(tester.element(key('import-panel'))), isNotNull);

      // Every fixed row still renders at the scaled size and
      // its color is a scheme TOKEN, not a literal.
      expect(textOf(tester, 'import-action-merge'),
          AisetEditorStrings.importActionMerge);
      expect(tester.widget<Text>(key('import-action-merge')).style?.color,
          paint.primaryText,
          reason: 'the mode line paints the scheme’s primary-text role');
      expect(tester.widget<Text>(key('import-merge-note')).style?.color,
          paint.secondaryText);
      expect(tester.widget<Text>(key('import-secrets-outcome')).style?.color,
          paint.secondaryText);
      expect(tester.widget<Semantics>(key('import-show-details-toggle')).properties.button,
          isTrue,
          reason: 'the toggle keeps its button semantics under scale');
      expect(find.descendant(of: key('import-show-details-toggle'),
          matching: find.byType(Text)), findsOneWidget,
          reason: 'and is still LABELLED BY TEXT at 2× scale');

      // The collapsed default and the reveal both behave the same
      // under dark + 2× scale.
      expect(key('import-candidate-body'), findsNothing,
          reason: 'default-collapsed under the host theme too');
      await tapToggle(tester);
      expect(key('import-candidate-body'), findsOneWidget);
      expect(
          tester.widget<EditableText>(key('import-candidate-body')).style.color,
          paint.primaryText,
          reason: 'the raw JSON body is token-colored under dark too');
      expect(tester.takeException(), isNull,
          reason: 'no overflow/render exception at 2× text scale '
              '(proposal_1.md 123-125: verified at increased text scale)');
    });
  });
}
