import 'package:aiset_core/aiset_core.dart'
    show AisetOperation, AisetOperationKind;
import 'package:aiset_flutter/aiset_flutter.dart' show AisetEditorController;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'l10n_goldens.dart';

// The shared test address of the ui-r2b `toolbar-tools` menu
// (`proposal_ui_update1.md` §7).
//
// HOW AN ENTRY IS ADDRESSED NOW. During ui-r2b the seam keyed its rows only
// positionally (`chrome-menu-item:<menuKey>:<index>`) and discarded
// `AisetChromeMenuItem.keyName`, so this file resolved each entry by its painted
// ARB label — a deliberate stopgap, because an index would silently
// point a test at a DIFFERENT command if the menu were ever reordered.
// `ui-r2b-c1` closed that gap (finding UIR2B-F1): the seam now renders the
// item's own stable key `chrome-menu-item:<menu>:name:<keyName>`, and `entry`
// below uses it. The label map (`labelOf`, `enabledHintOf`,
// `disabledHintOf`) stays, because the ARB label and the published
// semantics hint ARE the §40/D0 contract several suites assert on — they are no
// longer the ADDRESS of a row.
//
// The menu content exists ONLY WHILE OPEN (it is a floating
// surface, torn down on dismissal): every case must `openTools`
// first, and asserting the entries are GONE after a
// dismissal is a deliberate contract of §7, not an accident.
abstract final class ToolsMenu {
  /// The seam's list key inside the `toolbar-tools` presentation.
  static const String menuKey = 'chrome-menu:toolbar-tools';

  /// The seam's surface box for that menu.
  static const String panelKey = 'chrome-panel:toolbar-tools';

  /// The seam's modal scrim (the floating paths' outside tap).
  static const String scrimKey = 'chrome-scrim:toolbar-tools';

  /// The §D0/§7 entry order: Source · Export · Import ·
  /// Doctor · Last known good. Reload is NOT here — §6/§7 made it a
  /// primary-row button.
  ///
  /// UI-3 RETARGET, AND WHY THIS LIST IS STILL FIVE.
  /// `proposal_ui_update1.md` §15's ui-3 ruling grows the menu from five
  /// entries to NINE by appending the four view commands. The menu's
  /// TOTAL membership is [allEntryKeys]; this list is
  /// specifically "§7's five document/diagnostic commands", and it
  /// stays that for two reasons, neither of them convenience:
  ///
  ///  * `editor_ui1_scaffold_test` UI1-DOC-01 pins
  ///    `ToolsMenu.entryKeys.length == 5` with the reason naming §7's five
  ///    commands. That file is NOT this round's to edit, and its
  ///    claim is TRUE as stated: §7's five are
  ///    still exactly five, still in that order, still each with
  ///    its own label/hint/enablement assertion. Widening
  ///    [entryKeys] would have made a §7 statement silently mean a
  ///    §15 one — the exact "key exists, meaning moved"
  ///    class this project's fact 11 warns about;
  ///  * the per-command maps below ([labelOf],
  ///    [enabledHintOf], [disabledHintOf]) are keyed on §7's five plus
  ///    §15's four, so a caller that wants the whole menu asks for
  ///    [allEntryKeys] and a caller that wants §7's contract asks for
  ///    [entryKeys]. The two questions are different and now have
  ///    different names.
  ///
  /// [expectOpen]/[expectClosed] iterate the WHOLE
  /// [allEntryKeys]: every suite that calls them, including
  /// the ones this round may not edit, therefore gets
  /// STRICTER coverage (9 rows must exist while open and 9 must be
  /// gone when dismissed), never weaker.
  static const List<String> entryKeys = <String>[
    'toolbar-source',
    'operations-export',
    'operations-import',
    'operations-doctor',
    'operations-lkg',
  ];

  /// The four view commands §15's ui-3 ruling appends, in the
  /// ruling's own order: Expand all · Collapse all ·
  /// Show/Hide absent keys · Show values as text/fields.
  ///
  /// All four are ALWAYS ENABLED (§15: read-only view commands that
  /// touch no stored data), so none of them has a
  /// [disabledHintOf] entry and a future change that gives one a
  /// disabled hint is a contract change, not a hint change.
  static const List<String> viewEntryKeys = <String>[
    'view-expand-all',
    'view-collapse-all',
    'view-show-absent',
    'view-values-as-text',
  ];

  /// The whole menu, in painted order (§7's five, then
  /// §15's four). A case that asserts the menu's
  /// MEMBERSHIP or its SIZE asserts against this list.
  static const List<String> allEntryKeys = <String>[
    ...entryKeys,
    ...viewEntryKeys,
  ];

  /// The `AisetEditorStrings` golden an entry must paint in its
  /// REST state, i.e. the unambiguous address of the command behind
  /// the retired key.
  ///
  /// For the two §15 label-FLIP pairs this is the OFF
  /// state (`actionShowAbsent`, `actionValuesAsText`); their ON
  /// state is [labelOnOf]. The flip is the shipped
  /// `detailsTechnicalShow`/`detailsTechnicalHide` precedent
  /// (§15: the seam's `AisetChromeMenuItem` has no checked state,
  /// so the label names what the NEXT press does).
  static String labelOf(String entryKey) => switch (entryKey) {
        'toolbar-source' => AisetEditorStrings.actionShowSource,
        'operations-export' => AisetEditorStrings.actionExport,
        'operations-import' => AisetEditorStrings.actionImport,
        'operations-doctor' => AisetEditorStrings.actionDoctor,
        'operations-lkg' => AisetEditorStrings.actionLkg,
        'view-expand-all' => AisetEditorStrings.actionExpandAll,
        'view-collapse-all' => AisetEditorStrings.actionCollapseAll,
        'view-show-absent' => AisetEditorStrings.actionShowAbsent,
        'view-values-as-text' => AisetEditorStrings.actionValuesAsText,
        _ => throw ArgumentError('unknown Tools… entry key: $entryKey'),
      };

  /// The golden an entry paints in its ON state, or `null` for an entry
  /// with no two-state label.
  ///
  /// Only the two §15 toggles have one, and the pair is
  /// deliberately ONE resource each for the hint
  /// ([enabledHintOf] never changes with the state): that identity is
  /// what makes "the tooltip says what the screen reader hears" true in
  /// both states without a second string per state.
  static String? labelOnOf(String entryKey) => switch (entryKey) {
        'view-show-absent' => AisetEditorStrings.actionHideAbsent,
        'view-values-as-text' => AisetEditorStrings.actionValuesAsTree,
        _ => null,
      };

  /// The semantics label (the ARB hint) the entry publishes while
  /// ENABLED, or `null` when this round's hint for a disabled entry is
  /// the `hint*Disabled` resource instead.
  static String? enabledHintOf(String entryKey) => switch (entryKey) {
        'toolbar-source' => AisetEditorStrings.hintSourceToggle,
        'operations-export' => AisetEditorStrings.hintExport,
        'operations-import' => AisetEditorStrings.hintImport,
        'operations-doctor' => AisetEditorStrings.hintDoctor,
        'operations-lkg' => AisetEditorStrings.hintLkg,
        'view-expand-all' => AisetEditorStrings.hintExpandAll,
        'view-collapse-all' => AisetEditorStrings.hintCollapseAll,
        'view-show-absent' => AisetEditorStrings.hintShowAbsent,
        'view-values-as-text' => AisetEditorStrings.hintValuesAsText,
        _ => null,
      };

  /// The semantics label (the ARB hint) a DISABLED entry publishes: the
  /// §D0 honest reason naming the missing host seam.
  static String? disabledHintOf(String entryKey) => switch (entryKey) {
        'operations-export' => AisetEditorStrings.hintExportDisabled,
        'operations-import' => AisetEditorStrings.hintImportDisabled,
        'operations-doctor' => AisetEditorStrings.hintDoctorDisabled,
        'operations-lkg' => AisetEditorStrings.hintLkgDisabled,
        _ => null,
      };

  /// The ARB RESOURCE BEHIND A COMMAND, for every
  /// entry of the menu: the shared definition the
  /// menu entry and the quick button both read, so
  /// the §40 amendment's condition 1 ("one label text, reachable on
  /// every surface") is pinned against ONE copy of the string rather
  /// than three typed copies that could each drift.
  static String goldenHint(String entryKey) =>
      enabledHintOf(entryKey) ??
      (throw ArgumentError(
          'entry $entryKey has no persistent enabled hint golden'));

  static Finder key(String name) =>
      find.byKey(ValueKey<String>(name), skipOffstage: false);

  /// The menu row that PAINTS [labelOf(entryKey)].
  ///
  /// This is the seam's STABLE address
  /// (`chrome-menu-item:<menu>:name:<item.keyName>`, finding UIR2B-F1): the
  /// key the seam derives from the item's own `keyName`, so the assertion
  /// below is a statement about the COMMAND and not about a
  /// position §7's list happens to hold it at.
  ///
  /// It replaced a `Text` scan of the painted ARB label
  /// (the workaround this file carried while the seam threw `keyName`
  /// away). Both routes address the same row; the stable key
  /// additionally proves the seam really renders
  /// `AisetChromeMenuItem.keyName`, and it lands on the row's
  /// `Semantics` node — which is where `entrySemantics`/`entryEnabled`
  /// read the §D0 state, exactly as `_FlatButton` splits its
  /// anchor key from its value key.
  static Finder entry(WidgetTester tester, String entryKey) =>
      key('chrome-menu-item:$_menuKeyName:name:$entryKey');

  /// The seam's `keyName` the rows are namespaced under.
  static const String _menuKeyName = 'toolbar-tools';

  /// The visible label of the entry row [entryKey].
  static String entryLabel(WidgetTester tester, String entryKey) =>
      tester
          .widget<Text>(find
              .descendant(of: entry(tester, entryKey), matching: find.byType(Text))
              .first)
          .data!;

  /// The semantics label the entry row publishes (its ARB hint).
  static String entrySemantics(WidgetTester tester, String entryKey) =>
      tester.widget<Semantics>(entry(tester, entryKey)).properties.label!;

  /// Whether the entry is enabled: the seam's rows publish
  /// `Semantics(enabled:)`, and a disabled row holds no
  /// callback at all (§D0).
  static bool entryEnabled(WidgetTester tester, String entryKey) =>
      tester.widget<Semantics>(entry(tester, entryKey)).properties.enabled ==
      true;

  /// The menu list, present only while it is open.
  static Finder list() => key(menuKey);

  /// The `Tools…` button itself.
  static Finder button() => key('toolbar-tools');

  /// Opens the menu through the `Tools…` button and drains the seam's
  /// one-frame mount deferral plus its 200 ms transition.
  static Future<void> open(WidgetTester tester) async {
    await tester.tap(button(), warnIfMissed: false);
    await settle(tester);
  }

  /// Taps the entry [entryKey] of an ALREADY OPEN menu (see
  /// [openAndTap] for the one-liner that opens it first).
  static Future<void> tapEntry(WidgetTester tester, String entryKey) async {
    await tester.tap(entry(tester, entryKey), warnIfMissed: false);
    await settle(tester);
  }

  /// Opens the menu (if closed) and taps [entryKey]: the one-line
  /// replacement for the retired `tap('toolbar-operations')` then
  /// `tap('operations-*')` idiom.
  static Future<void> openAndTap(WidgetTester tester, String entryKey) async {
    if (list().evaluate().isEmpty) await open(tester);
    await tapEntry(tester, entryKey);
  }

  /// Dismisses the menu the way a user dismisses a popup: the OUTSIDE
  /// tap.
  ///
  /// The theatre path owns a keyed scrim
  /// (`chrome-scrim:toolbar-tools`); the host-route path uses the
  /// route's OWN `ModalBarrier`, which the SDK keys, so there the
  /// outside tap is delivered as a pointer-down on the barrier area
  /// above the surface. Both are driven at the very top of the
  /// cover: the menu hangs under its anchor, so a point
  /// near the top of the box is guaranteed to be OUTSIDE
  /// the surface at any text scalar (tapping the scrim's
  /// CENTRE would hit the panel once the list is tall).
  static Future<void> dismiss(WidgetTester tester) async {
    final Finder scrim = key(scrimKey);
    if (scrim.evaluate().isNotEmpty) {
      final Rect box = tester.getRect(scrim);
      await tester.tapAt(Offset(box.center.dx, box.top + 2));
    } else {
      // §2 path 1: the route barrier covers the viewport.
      final Size view = tester.view.physicalSize
        / tester.view.devicePixelRatio;
      await tester.tapAt(Offset(view.width / 2, 2));
    }
    await settle(tester);
  }

  /// Drains the seam's mount deferral and out-transition. The
  /// 60 ms steps cover the 200 ms transition without a `pumpAndSettle`
  /// timeout against a live route/overlay animation (the
  /// idiom `chrome_presentation_seam_test.dart` uses).
  static Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  /// Asserts the menu and ALL of its entries are gone: correct
  /// §7 behavior (a floating surface keeps no layout and no
  /// commands), so the suites that used to find
  /// `operations-*` keys inline must now assert their absence
  /// deliberately rather than by accident.
  ///
  /// Iterates [allEntryKeys] (§7's five PLUS §15's four): see
  /// [expectOpen] for why strengthening the shared helper is
  /// the retarget that preserves every caller's meaning.
  static void expectClosed(WidgetTester tester) {
    expect(list(), findsNothing, reason: 'the Tools… menu is closed');
    for (final entryKey in allEntryKeys) {
      expect(entry(tester, entryKey), findsNothing,
          reason: '`$entryKey` exists only while the menu is open (§7)');
    }
  }

  /// Asserts the menu is open with all of its entries: §7's
  /// five document/diagnostic commands and the four §15
  /// view commands.
  ///
  /// THE RETARGET, STATED: ui-r2b delivered this helper as "the five
  /// §7 entries". §15 grows the menu to nine, so a helper that
  /// kept listing five would now UNDER-assert on every caller — including
  /// the suites this round is not permitted to edit
  /// (`editor_chrome_tooltip_test`, `editor_pinned_chrome_ui1_test`,
  /// `editor_toolbar_keyboard_tb_test`, `editor_ui1_scaffold_test`), all of
  /// which call [expectOpen]/[expectClosed] to mean "the whole menu is
  /// there" / "none of it is left". Widening the ITERATED LIST
  /// therefore strengthens every one of those cases (9 rows must
  /// exist while open; 9 must be gone after a dismissal) and retires no
  /// assertion — the meaning-preserving direction of the retarget
  /// rule. The per-command assertions of the original five
  /// (label, hint, enablement, "Reload is NOT among
  /// them") live in TT-05/TT-12 and are asserted against the
  /// nine-entry list below.
  static void expectOpen(WidgetTester tester) {
    expect(list(), findsOneWidget,
        reason: 'the seam mounted the Tools… list');
    for (final entryKey in allEntryKeys) {
      expect(entry(tester, entryKey), findsOneWidget,
          reason: '$entryKey (${labelOf(entryKey)}) is an entry of the '
              'menu (§7 + §15)');
    }
  }
}

/// The command run of §7, as a test address: the six equal-width
/// primary controls.
abstract final class ToolbarRow {
  /// The six controls, in §7's order.
  static const List<String> keys = <String>[
    'toolbar-validate',
    'toolbar-apply',
    'toolbar-revert',
    'toolbar-reload',
    'details-technical-toggle',
    'toolbar-tools',
  ];

  static Finder key(String name) =>
      find.byKey(ValueKey<String>(name), skipOffstage: false);

  /// The painted widths of the six controls.
  static List<double> widths(WidgetTester tester) =>
      <double>[for (final name in keys) tester.getSize(key(name)).width];

  /// The controllers' dirty-state fixture: one staged operation,
  /// so `toolbar-apply` and `toolbar-revert` are ENABLED (a disabled
  /// control greys out and would test the wrong paint branch).
  static Future<void> makeDirty(AisetEditorController controller) async {
    await controller.stageOperation(const AisetOperation(
        kind: AisetOperationKind.set, path: '/ui/volume', valueText: '7'));
  }
}

/// The two quick view commands of `proposal_ui_update1.md` §15's ui-3
/// ruling, as a test address: the small square glyph buttons that
/// DUPLICATE `view-expand-all`/`view-collapse-all` in the pinned command
/// chrome (the user asked for one-tap access on a large tree).
///
/// WHY THE NAMES LIVE HERE AND NOT IN EACH SUITE. The §40 amendment's
/// condition 1 is satisfied by ONE resource
/// (`hintExpandAll`) serving THREE surfaces at once: the menu
/// entry's hint, the quick button's semantics label and the quick
/// button's tooltip. A suite that retyped the sentence
/// would test its own copy; a suite that reads
/// [hintOf] tests the resource, and the
/// duplicate-consistency case (U3-DUP) can then state the identity
/// "menu hint == button semantics == the golden" as ONE
/// expression over both addresses.
abstract final class QuickRow {
  /// The row's own key, on the `Wrap` that holds the pair — the
  /// address a geometry case measures to prove the line
  /// exists and is not inside §7's measured run.
  static const String rowKey = 'toolbar-quick-commands';

  /// The two buttons, in the ruling's painted order
  /// (`Expand all` first, then `Collapse all`, exactly as
  /// §15 lists them and as `viewEntryKeys` orders the menu pair).
  static const List<String> keys = <String>[
    'toolbar-expand-all',
    'toolbar-collapse-all',
  ];

  /// The menu entry each button duplicates (§15:
  /// "both pairs drive the SAME `controller.expandAll()`/
  /// `collapseAll()`, so they can never diverge in state").
  static String menuEntryOf(String quickKey) => switch (quickKey) {
        'toolbar-expand-all' => 'view-expand-all',
        'toolbar-collapse-all' => 'view-collapse-all',
        _ => throw ArgumentError('unknown quick command key: $quickKey'),
      };

  /// The ONE ARB resource a button's semantics label AND its tooltip
  /// both carry — the same string the paired menu entry
  /// publishes as its hint.
  static String hintOf(String quickKey) =>
      ToolsMenu.enabledHintOf(menuEntryOf(quickKey))!;

  /// The golden for the button's only visible content, the
  /// localized TEXT glyph (§17: the library renders bare, so no
  /// Material `Icons.*` symbol exists here).
  static String glyphOf(String quickKey) => switch (quickKey) {
        'toolbar-expand-all' => AisetEditorStrings.glyphExpandAll,
        'toolbar-collapse-all' => AisetEditorStrings.glyphCollapseAll,
        _ => throw ArgumentError('unknown quick command key: $quickKey'),
      };

  static Finder key(String name) =>
      find.byKey(ValueKey<String>(name), skipOffstage: false);
}
