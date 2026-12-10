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
  static const List<String> entryKeys = <String>[
    'toolbar-source',
    'operations-export',
    'operations-import',
    'operations-doctor',
    'operations-lkg',
  ];

  /// The `AisetEditorStrings` golden an entry must paint, i.e. the
  /// unambiguous address of the command behind the retired key.
  static String labelOf(String entryKey) => switch (entryKey) {
        'toolbar-source' => AisetEditorStrings.actionShowSource,
        'operations-export' => AisetEditorStrings.actionExport,
        'operations-import' => AisetEditorStrings.actionImport,
        'operations-doctor' => AisetEditorStrings.actionDoctor,
        'operations-lkg' => AisetEditorStrings.actionLkg,
        _ => throw ArgumentError('unknown Tools… entry key: $entryKey'),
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
  static void expectClosed(WidgetTester tester) {
    expect(list(), findsNothing, reason: 'the Tools… menu is closed');
    for (final entryKey in entryKeys) {
      expect(entry(tester, entryKey), findsNothing,
          reason: '`$entryKey` exists only while the menu is open (§7)');
    }
  }

  /// Asserts the menu is open with all five §7 entries.
  static void expectOpen(WidgetTester tester) {
    expect(list(), findsOneWidget,
        reason: 'the seam mounted the Tools… list');
    for (final entryKey in entryKeys) {
      expect(entry(tester, entryKey), findsOneWidget,
          reason: '$entryKey (${labelOf(entryKey)}) is an entry of the menu');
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
