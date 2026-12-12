import 'dart:io';

import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:aiset_flutter/l10n/app_localizations.dart';
import 'package:flutter/material.dart'
    show ColorScheme, MaterialApp, Scaffold, Theme, ThemeData;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_utils/l10n_goldens.dart';
import 'test_utils/render_fixtures.dart';
import 'test_utils/tools_menu.dart';

// Stage-4 slice UI-1 (`proposal_stage4_service_operations.md` §D0/§B/§C,
// `SPEC.md` amendment 14): the shared panel scaffold `AisetEditorPanel`
// and the document-operations overflow command. UI-1 ships NO panel body
// and NO host seam — its contract is exactly: the command renders,
// opens/closes, lists the operations as DISABLED entries with the
// ARB "not wired" hints, and tapping one does nothing.
//
// ui-r2b RETARGET (`proposal_ui_update1.md` §7). The overflow
// this file addresses is now the ONE `toolbar-tools`
// menu (the two buttons `toolbar-document` and
// `toolbar-operations` are retired), and its content is presented
// through the §2 seam rather than being an inline `Column`. Every §B
// assertion below keeps its MEANING and changes only its
// address:
//
//  * "the overflow is the LAST command child" ->
//    `toolbar-tools` is the last of §7's six primary controls;
//  * "the four operations are present-but-disabled with the ARB
//    not-wired hints" -> the five §7 entries, with the SAME enablement
//    per host-seam state, now inside the popup;
//  * "a disabled tap does nothing" and "an enabled entry closes the
//    list and opens its panel" (§D0) -> unchanged, plus the
//    §7 fact that the closed menu keeps NO entries;
//  * "a reload closes the overflow" (§D0) -> the seam's modal
//    scrim is now the user path (the reset hook stays
//    as the defensive one), and the controller-swap hook
//    is asserted directly because it is still reachable.
//
// The menu rows are resolved by their painted ARB label through
// `test_utils/tools_menu.dart`, because the seam keys its
// rows by index and never renders the item's `keyName` (finding
// UIR2B-F1). That is stronger than an index: a
// re-ordered menu cannot silently point an assertion at a
// different command.
//
// Conventions copied from the 4d suite (`editor_raw_source_test.dart`):
// a memory-backed REAL service + bootstrap, the editor pumped BARE,
// chrome asserted through the `AisetEditorStrings` goldens, the 6-pump
// `settle` drain.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // The four operations (§B/§C), in the pinned entry order.
  const List<String> kEntryKeys = [
    'operations-import',
    'operations-export',
    'operations-doctor',
    'operations-lkg',
  ];
  // Since slice UI-2a the Doctor entry is a real command and since UI-5 so is
  // LKG (a live read-only query, no host seam). Import/Export stay disabled
  // until the HOST wires their seam (§D0: no seam, a disabled command).
  const List<String> kDisabledEntryKeys = [
    'operations-import',
    'operations-export',
  ];
  const Map<String, String> kLabels = {
    'operations-import': AisetEditorStrings.actionImport,
    'operations-export': AisetEditorStrings.actionExport,
    'operations-doctor': AisetEditorStrings.actionDoctor,
    'operations-lkg': AisetEditorStrings.actionLkg,
  };
  const Map<String, String> kDisabledHints = {
    'operations-import': AisetEditorStrings.hintImportDisabled,
    'operations-export': AisetEditorStrings.hintExportDisabled,
    'operations-doctor': AisetEditorStrings.hintDoctorDisabled,
  };

  Finder key(String keyName) =>
      find.byKey(ValueKey<String>(keyName), skipOffstage: false);

  /// The toolbar's command `Wrap` — the ancestor Wrap
  /// of the `toolbar-tools` overflow (§7: the overflow
  /// is the row's LAST control, so it is still the right
  /// anchor for "which Wrap is the command run").
  Finder toolbarWrapFinder(WidgetTester tester) {
    final finder =
        find.ancestor(of: key('toolbar-tools'), matching: find.byType(Wrap));
    expect(finder, findsOneWidget,
        reason: 'the overflow sits in exactly one ancestor Wrap');
    return finder;
  }

  /// The widgets stored as the toolbar Wrap's children, in
  /// their Wrap order (each is a `_FlatButton` or `_ChipBox`
  /// that renders a Semantics with its key
  /// inside its subtree).
  List<Widget> toolbarWrapChildren(WidgetTester tester) =>
      tester.widget<Wrap>(toolbarWrapFinder(tester)).children.toList();

  /// Whether the Wrap child [index] is the widget whose
  /// subtree carries the `keyName` Semantics key.
  bool childCarriesKey(WidgetTester tester, int index, String keyName) {
    final children = toolbarWrapChildren(tester);
    if (index < 0 || index >= children.length) return false;
    return find
        .descendant(
            of: find.byWidget(children[index]), matching: key(keyName))
        .evaluate()
        .isNotEmpty;
  }

  /// The visible label of a `_FlatButton` — the descendant
  /// `Text` under its `Semantics` key (the
  /// `l10n_app_localizations_test.dart` reader).
  String descendantText(WidgetTester tester, String keyName) => tester
      .widget<Text>(
          find.descendant(of: key(keyName), matching: find.byType(Text)))
      .data!;

  String semanticsLabel(WidgetTester tester, String keyName) =>
      tester.widget<Semantics>(key(keyName)).properties.label!;

  bool? semanticsEnabled(WidgetTester tester, String keyName) =>
      tester.widget<Semantics>(key(keyName)).properties.enabled;

  /// The `BoxDecoration` the toolbar button [keyName]
  /// paints — the reader for the VISUAL row 1 emphasis.
  /// The emphasized button is exactly one `DecoratedBox`
  /// below its `Semantics` node.
  BoxDecoration buttonDecoration(WidgetTester tester, String keyName) =>
      tester.widget<DecoratedBox>(
          find.descendant(of: key(keyName), matching: find.byType(DecoratedBox)))
          .decoration as BoxDecoration;

  /// The outline color and width a toolbar button paints.
  Color buttonOutlineColor(WidgetTester tester, String keyName) =>
      (buttonDecoration(tester, keyName).border! as Border).top.color;

  double buttonOutlineWidth(WidgetTester tester, String keyName) =>
      (buttonDecoration(tester, keyName).border! as Border).top.width;

  /// The style the label under [keyName] carries. The toolbar
  /// button merges its color/weight into the `Text`
  /// widget's own style, so reading the widget (not
  /// the render object) sees exactly the emphasized
  /// properties without a `flutter/rendering.dart` import.
  TextStyle buttonLabelStyle(WidgetTester tester, String keyName) =>
      tester
          .widget<Text>(
              find.descendant(of: key(keyName), matching: find.byType(Text)))
          .style!;

  /// Drains the async fetches (the 4d pattern).
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
    }
  }

  Future<AisetEditorController> pumpEditor(
    WidgetTester tester, {
    Principal? principal,
    Size stage = const Size(1200, 8000),
  }) async {
    tester.view.physicalSize = stage;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = await openRenderController(
      principal: principal ?? Principal.demo(),
    );
    await tester.pumpWidget(AisetEditor(controller: controller));
    await tester.pump();
    return controller;
  }

  /// Opens the ONE §7 overflow through the seam.
  Future<void> openOverflow(WidgetTester tester) async {
    await ToolsMenu.open(tester);
    // The suite family's own drain is one pump shorter than
    // the seam's transition; the shared helper already settled,
    // so this only guarantees the frame the assertions read.
    await settle(tester);
  }

  /// §7 merged the retired `toolbar-document` overflow's
  /// entries into the one `Tools…` menu, so pressing the
  /// overflow IS reaching the list that holds Source
  /// (Reload left the overflow entirely and is a primary
  /// control, §6/§7). The name is kept as an alias of
  /// `openOverflow` for the two callers that reach the
  /// list to toggle the panel.
  Future<void> openDocumentTools(WidgetTester tester) =>
      openOverflow(tester);

  // -- B: the overflow command ------------------------------------------------

  // §B's overflow, which `proposal_ui_update1.md` §7
  // collapsed into the single `toolbar-tools` menu. The group is
  // RENAMED (its old title named the retiring key) while
  // every case keeps its UI1-OVR-* id and its meaning.
  group('the toolbar-tools overflow (UI-1 §B, §7 popup)', () {
    // §B's rule, retargeted to §7's row: the OVERFLOW is
    // the LAST control of the command run at both breakpoints.
    // §7 changed the row's MEMBERSHIP (six equal-width
    // controls instead of five, the two overflow BUTTONS
    // collapsed into one) without changing that rule, so the
    // assertion is now about the six plus `toolbar-tools` last.
    testWidgets('UI1-OVR-01: the single Tools… overflow renders as the LAST '
        'Wrap CHILD in the toolbar command run at BOTH '
        'breakpoints, after Reload and Details (§7 supersedes VISUAL '
        'row 1: Source is a menu entry, Reload is a primary control)',
        (tester) async {
      for (final width in const <double>[360, 1600]) {
        await pumpEditor(tester, stage: Size(width, 8000));
        expect(key('toolbar-tools'), findsOneWidget,
            reason: 'the overflow renders at ${width}px');
        final children = toolbarWrapChildren(tester);
        // Clean fixture: no `toolbar-dirty` chip; the
        // Wrap has exactly §7's six command children.
        expect(children.length, 6,
            reason: 'six command children at ${width}px (§7: Validate, '
                'Apply, Discard, Reload, Details, Tools…)');
        expect(childCarriesKey(tester, children.length - 1, 'toolbar-tools'),
            isTrue,
            reason: 'toolbar-tools is the LAST Wrap child at '
                '${width}px (§B rule, this is the '
                'explicit statement, not just the code)');
        // §7's full order, asserted rather than implied by
        // "the last one".
        const order = [
          'toolbar-validate',
          'toolbar-apply',
          'toolbar-revert',
          'toolbar-reload',
          'details-technical-toggle',
          'toolbar-tools',
        ];
        for (var i = 0; i < order.length; i++) {
          expect(childCarriesKey(tester, i, order[i]), isTrue,
              reason: 'Wrap child $i is ${order[i]} at ${width}px (§7 '
                  'order; Reload and the disclosure joined the run and the '
                  'two retired overflow buttons left it)');
        }
        // Source is STILL not a top-level command: with the
        // overflow closed it is not in the tree at all (§D0's
        // floating content).
        expect(key('toolbar-source'), findsNothing,
            reason: 'toolbar-source left the top-level command run and the '
                'menu is closed (§7)');
        // And the retired overflow buttons are gone, so the
        // "second-to-last is the OTHER overflow" clause of
        // VISUAL row 1 cannot come back.
        for (final retired in const [
          'toolbar-document',
          'toolbar-operations'
        ]) {
          expect(key(retired), findsNothing,
              reason: '$retired is the inline overflow §7 retires');
        }
        // Reload is a PRIMARY control now (§6/R4): it is in
        // the run even with the menu closed.
        expect(key('toolbar-reload'), findsOneWidget,
            reason: 'Reload is a visible primary button, not a '
                'menu entry (§6, §7)');
      }
    });

    testWidgets('UI1-OVR-01b: the dirty chip renders AFTER the overflow '
        'physically (the last command-run surface), so the overflow '
        'stays the LAST COMMAND CHILD with the chip excluded',
        (tester) async {
      final controller = await pumpEditor(tester, stage: const Size(1600, 8000));
      await controller.stageOperations(const [
        AisetOperation(
            kind: AisetOperationKind.set, path: '/ui/volume', valueText: '7'),
      ]);
      await settle(tester);
      expect(key('toolbar-dirty'), findsOneWidget,
          reason: 'dirty fixture: the chip renders after every command, '
              'exactly as it did as the Wrap\'s last child in UI-1');
      // §7 moved the chip OUT of the command `Wrap` on to its own
      // line: it is state, not one of the six equal-width controls,
      // and letting it join the Wrap would put a
      // non-command inside the shared-width measurement.
      final children = toolbarWrapChildren(tester);
      expect(children.length, 6,
          reason: 'the Wrap still holds exactly the six commands '
              'when the document is dirty');
      expect(childCarriesKey(tester, children.length - 1, 'toolbar-tools'),
          isTrue,
          reason: 'the overflow is the last COMMAND child even '
              'with the dirty chip present: the §B rule is '
              'about the COMMAND run, and the chip is not '
              'a command');
      expect(
          tester.getRect(key('toolbar-dirty')).top,
          greaterThan(tester.getRect(key('toolbar-tools')).bottom - 0.01),
          reason: 'the chip is physically BELOW the run (the same '
              'last-position fact UI-1 pinned inside the Wrap)');
      // Non-vacuity: the chip did not silently join the measured group.
      expect(children.any((child) => find
              .descendant(of: find.byWidget(child), matching: key('toolbar-dirty'))
              .evaluate()
              .isNotEmpty),
          isFalse,
          reason: 'the badge is NOT a command `Wrap` child');
    });

    // The MEANING of UI1-OVR-02 is preserved exactly: the overflow
    // works with NO `MaterialApp` ancestor (amendment 16),
    // and its entries keep their per-seam enablement and their
    // ARB "not wired" hints. Only the ADDRESS changed (§7
    // moved the entries into the seam's popup, and
    // `ToolsMenu` resolves the seam's index-keyed rows by
    // their painted label, finding UIR2B-F1).
    testWidgets('UI1-OVR-02: the overflow renders and opens in a '
        'BARE tree with NO MaterialApp ancestor (§2 presents it '
        'through the library\'s own theatre, which is why the '
        'bare-host contract survives the popup)',
        (tester) async {
      final controller = await pumpEditor(tester);
      expect(
          find.ancestor(
              of: find.byType(AisetEditor), matching: find.byType(MaterialApp)),
          findsNothing,
          reason: 'this pump is the amendment-16 bare tree');

      expect(ToolsMenu.list(), findsNothing, reason: 'closed by default');
      await openOverflow(tester);
      expect(ToolsMenu.list(), findsOneWidget,
          reason: 'one tap opens the list with no MaterialApp ancestor');
      expect(tester.takeException(), isNull);

      // All §7 entries are present. §B pinned FOUR
      // operations; §7 adds the raw Source view to the
      // same overflow (the retired `toolbar-document`
      // list's entry), so the list is FIVE.
      ToolsMenu.expectOpen(tester);
      for (final entryKey in kEntryKeys) {
        expect(ToolsMenu.entry(tester, entryKey), findsOneWidget,
            reason: '$entryKey is still an entry of the overflow (§B '
                'order unchanged; Source is the additional §7 entry)');
      }
      // Import/Export are DISABLED (§D0: no host seam, no fake command).
      // Doctor became a REAL command with slice UI-2a and LKG with UI-5:
      // neither needs a host seam, both are a live read-only core call the
      // editor wires unconditionally.
      for (final entryKey in kDisabledEntryKeys) {
        expect(ToolsMenu.entryEnabled(tester, entryKey), isFalse,
            reason: '$entryKey is DISABLED: no host seam is wired, '
                'so a real command cannot fire');
      }
      expect(ToolsMenu.entryEnabled(tester, 'operations-doctor'), isTrue,
          reason: 'operations-doctor is ENABLED since UI-2a (§D3: the '
              'report-only diagnosis needs no seam)');
      expect(ToolsMenu.entryEnabled(tester, 'operations-lkg'), isTrue,
          reason: 'operations-lkg is ENABLED since UI-5 (§D4: a live '
              'read-only query needs no host seam)');
      // §7: Source is always enabled too (a read command).
      expect(ToolsMenu.entryEnabled(tester, 'toolbar-source'), isTrue,
          reason: 'the raw source view is a read command with no host seam');
      // The labels are the ARB `action*` resources; the hints
      // are the `hint*Disabled` resources (§D0: the hint names what
      // is missing).
      for (final entryKey in kDisabledEntryKeys) {
        expect(ToolsMenu.entryLabel(tester, entryKey), kLabels[entryKey],
            reason: '$entryKey shows its action* label');
        expect(ToolsMenu.entrySemantics(tester, entryKey),
            kDisabledHints[entryKey],
            reason: '$entryKey publishes its hint*Disabled as the '
                'semantics label — the honest reason it is disabled');
      }
      expect(ToolsMenu.entryLabel(tester, 'operations-doctor'),
          kLabels['operations-doctor'],
          reason: 'the Doctor entry keeps its action* label when enabled');
      expect(ToolsMenu.entrySemantics(tester, 'operations-doctor'),
          AisetEditorStrings.hintDoctor,
          reason: 'the enabled Doctor entry publishes hintDoctor (UI-2a), '
              'not the stale hintDoctorDisabled');
      expect(ToolsMenu.entryLabel(tester, 'operations-lkg'),
          kLabels['operations-lkg'],
          reason: 'the LKG entry keeps its action* label when enabled');
      expect(ToolsMenu.entrySemantics(tester, 'operations-lkg'),
          AisetEditorStrings.hintLkg,
          reason: 'the enabled LKG entry publishes hintLkg (UI-5), '
              'not the stale hintLkgDisabled');

      // The overflow's own hint (§B: `hintOperations`, re-valued
      // for §7 so the short label names every entry).
      expect(semanticsLabel(tester, 'toolbar-tools'),
          AisetEditorStrings.hintOperations);

      // Tapping every disabled entry does NOTHING: no panel,
      // no state mutation, no exception (§D "no-op command handlers").
      final draftBefore = controller.pendingOperations.length;
      for (final entryKey in kDisabledEntryKeys) {
        await tester.tap(ToolsMenu.entry(tester, entryKey),
            warnIfMissed: false);
        await settle(tester);
      }
      expect(tester.takeException(), isNull,
          reason: 'a disabled entry never throws (its onTap is literally null)');
      expect(controller.pendingOperations.length, draftBefore,
          reason: 'a disabled entry mutates nothing');
      expect(ToolsMenu.list(), findsOneWidget,
          reason: 'the menu is still open: a disabled tap has no '
              'action at all');
      // UI-2a's enabled Doctor entry DOES act: it closes the list and
      // opens the panel (pinned in editor_ui2a_doctor_test.dart).
      await tester.tap(ToolsMenu.entry(tester, 'operations-doctor'),
          warnIfMissed: false);
      await settle(tester);
      expect(ToolsMenu.list(), findsNothing,
          reason: 'the enabled Doctor entry closes the overflow and opens '
              'its panel (UI-2a + §7: the content leaves with the surface)');
      expect(tester.takeException(), isNull);
      // Leave the panel open state closed for any later steps.
      await tester.tap(key('panel-close'), warnIfMissed: false);
      await settle(tester);
    });

    // UI1-OVR-05, restored by the ui-r2b migration
    // round. The prep that retargeted this group
    // folded the per-principal clause into UI1-OVR-02 and
    // dropped the case; that lost the ONE assertion
    // that addressed a NON-demo principal's view of the
    // overflow. §D0's rule is
    // specifically that an entry is NEVER HIDDEN for a
    // permission and that the CALL — not the chrome — is
    // gated (HUI-09), so the read-only read below is not
    // redundant with UI1-OVR-02's demo-principal read:
    // a regression that greyed Doctor/LKG for a
    // read-only principal would pass OVR-02 and fail here.
    testWidgets('UI1-OVR-05: the overflow is universally present and '
        'per-command DISABLED across principals (per-principal enablement '
        'is a UI-2..5 concern; the two host-seam entries stay '
        'disabled for every principal)', (tester) async {
      final readOnly =
          Principal('ui1-readonly', {AisetPermission.readEffective});
      expect(readOnly.has(AisetPermission.write), isFalse,
          reason: 'precondition: this actor really lacks settings_write, '
              'so the read below is about a principal that cannot act');
      await pumpEditor(tester, principal: readOnly);
      expect(key('toolbar-tools'), findsOneWidget,
          reason: 'the overflow is not conditional on write permissions '
              '(§D0 "never hidden, always present")');
      await openOverflow(tester);
      expect(ToolsMenu.list(), findsOneWidget);
      // Present, not hidden, for this principal too.
      ToolsMenu.expectOpen(tester);
      // The two host-seam entries: DISABLED (no seam), and the
      // SAME disabled state the demo principal sees.
      for (final entryKey in kDisabledEntryKeys) {
        expect(ToolsMenu.entry(tester, entryKey), findsOneWidget,
            reason: '$entryKey is present for a read-only principal');
        expect(ToolsMenu.entryEnabled(tester, entryKey), isFalse,
            reason: '$entryKey disabled for a read-only principal too');
      }
      // Doctor and LKG are ENABLED for this principal: their
      // gate lives in the CORE call and the panel paints the
      // FORBIDDEN, so the chrome must not pre-judge it. This is
      // the clause that exists nowhere else in the suite.
      expect(ToolsMenu.entryEnabled(tester, 'operations-doctor'), isTrue,
          reason: 'Doctor is universally available (UI-2a): §D3 gates the '
              'CALL on settings_read_effective and renders the FORBIDDEN in '
              'the panel instead of greying the command');
      expect(ToolsMenu.entryEnabled(tester, 'operations-lkg'), isTrue,
          reason: 'LKG is universally available (UI-5): §D0/§D4 gate the '
              'CALL on settings_load_lkg and render the FORBIDDEN inside the '
              'panel instead of greying the command, so a read-only '
              'principal still gets the enabled entry');
      // Source too: a read command with no host seam.
      expect(ToolsMenu.entryEnabled(tester, 'toolbar-source'), isTrue,
          reason: 'the raw source view grants nothing the principal does '
              'not already have (§7: always enabled)');
      expect(tester.takeException(), isNull);
    });

    testWidgets('UI1-OVR-03: tapping `Tools…` again CLOSES the dropdown and '
        'an outside tap closes it (the §D0 '
        'tap-outside rule, now answered by the seam\'s modal scrim); '
        'the two are non-racing because the toolbar sits OUTSIDE the body '
        'tap-listener',
        (tester) async {
      await pumpEditor(tester);

      await openOverflow(tester);
      expect(ToolsMenu.list(), findsOneWidget);

      // Re-tap `Tools…`: toggles CLOSED, not closed-then-reopened.
      await tester.tap(key('toolbar-tools'), warnIfMissed: false);
      await settle(tester);
      expect(ToolsMenu.list(), findsNothing,
          reason: 'the toolbar is outside the body Listener, so the same '
              'tap that opens can also close (no race)');

      // Re-open, then tap on the tree body: the §D0 outside tap.
      await openOverflow(tester);
      expect(ToolsMenu.list(), findsOneWidget);
      await tester.tap(key('row-title:/ui/volume'), warnIfMissed: false);
      await settle(tester);
      expect(ToolsMenu.list(), findsNothing,
          reason: 'a pointer-down aimed at the tree closes the dropdown (§D0). '
              'Mechanism note for §7: in the floating presentation the '
              'seam\'s modal scrim is what takes that down and '
              'runs onClose, which is the stronger form of the '
              'retired body-Listener rule (and why no row command '
              'fires on the same press).');
      expect(tester.takeException(), isNull);
    });

    // §D0's "a reload closes it" and the controller-swap
    // reset, retargeted to §7. The retired idiom (tap the
    // `toolbar-document` entry for Reload) is
    // impossible now: Reload is a primary control and the open
    // menu is MODAL, so a press aimed at it is taken by
    // the scrim. Both §D0 obligations are still
    // asserted, by the paths that are actually reachable.
    testWidgets('UI1-OVR-04: a RELOAD closes the dropdown (§D0: "a reload '
        'closes it"), and the reload itself is one press from '
        'the primary row (§6/R4: Reload is not a menu entry)',
        (tester) async {
      await pumpEditor(tester);
      await openOverflow(tester);
      expect(ToolsMenu.list(), findsOneWidget);

      // §6: Reload left the overflow for the primary row, so it
      // is reachable WITHOUT opening anything - which is
      // the whole point of R4.
      expect(
          find
              .descendant(
                  of: ToolsMenu.list(),
                  matching: find.text(AisetEditorStrings.actionReload))
              .evaluate()
              .length,
          0,
          reason: 'Reload is NOT a Tools… entry (§7 lists '
              'Source/Export/Import/Doctor/LKG only)');
      expect(key('toolbar-reload'), findsOneWidget,
          reason: 'it is a visible primary control instead');

      // Close the menu the reachable way, then reload.
      await tester.tap(key('toolbar-tools'), warnIfMissed: false);
      await settle(tester);
      expect(ToolsMenu.list(), findsNothing);
      await tester.tap(key('toolbar-reload'), warnIfMissed: false);
      await settle(tester);
      expect(key('toolbar-status'), findsOneWidget,
          reason: 'precondition: the reload ran and answered on the '
              'status line - one press, no menu involved (§6/R4)');

      // §D0's "a reload closes it", observed as the reader
      // does: a reload NEVER leaves a stale menu open. The
      // MECHANISM is now the seam's modal scrim rather than
      // the handler's reset line (finding UIR2B-F4):
      // the press aimed at `Reload` is taken by the scrim,
      // which closes the menu and fires NO command, and the next
      // press reloads with no menu left to go stale.
      await openOverflow(tester);
      expect(ToolsMenu.list(), findsOneWidget);
      await tester.tap(key('toolbar-reload'), warnIfMissed: false);
      await settle(tester);
      expect(ToolsMenu.list(), findsNothing,
          reason: 'the reload press did not leave the menu open '
              '(§D0, via the scrim)');
      await tester.tap(key('toolbar-reload'), warnIfMissed: false);
      await settle(tester);
      expect(key('toolbar-status'), findsOneWidget,
          reason: 'and the reload itself still runs on the next press');
      expect(tester.takeException(), isNull);
    });
  });

  // -- B2: the VISUAL row 1 emphasis and the document tools ----

  group('the toolbar emphasis and the Source/Reload entry points '
      '(proposal_1.md VISUAL row 1, as amended by proposal_ui_update1.md '
      '§6/§7)', () {
    testWidgets('UI1-EMP-01: the top-level group reads Validate | '
        'Apply changes (N) | Discard | Reload | Details | Tools…, and the '
        'primary action is heavier than the secondary one (§7: '
        'six equal-width controls, emphasis by COLOUR only)',
        (tester) async {
      final controller =
          await pumpEditor(tester, stage: const Size(1600, 8000));
      // The emphasis is only meaningful for ENABLED buttons (a
      // disabled one always greys out), so create the dirty state
      // the row is about.
      await controller.stageOperation(const AisetOperation(
          kind: AisetOperationKind.set, path: '/ui/volume', valueText: '7'));
      await settle(tester);
      final children = toolbarWrapChildren(tester);
      const expectedOrder = [
        'toolbar-validate',
        'toolbar-apply',
        'toolbar-revert',
        'toolbar-reload',
        'details-technical-toggle',
        'toolbar-tools',
      ];
      // 6 commands + the dirty chip of the dirty fixture, which
      // §7 moved onto its own line under the run.
      expect(children.length, expectedOrder.length);
      for (var i = 0; i < expectedOrder.length; i++) {
        expect(childCarriesKey(tester, i, expectedOrder[i]), isTrue,
            reason: 'Wrap child $i is ${expectedOrder[i]} '
                '(§7: VISUAL row 1\'s routine decisions, plus Reload '
                'and the disclosure, minus the two retired overflows)');
      }
      expect(key('toolbar-dirty'), findsOneWidget,
          reason: 'the badge stays a separate surface after the '
              'run (§7); it is deliberately NOT a Wrap child, '
              'because it is state and not one of the six '
              'equal-width commands');

      final theme = AisetTheme.of(tester.element(key('toolbar-apply')));
      // PRIMARY: the accent outline + label at the heaviest
      // control weight, and a heavier border.
      expect(buttonOutlineColor(tester, 'toolbar-apply'), theme.colors.accent,
          reason: 'the primary action outlines with the accent, not the '
              'hairline (no new color: an existing role)');
      expect(buttonOutlineWidth(tester, 'toolbar-apply'), 2.0);
      expect(buttonLabelStyle(tester, 'toolbar-apply').color,
          theme.colors.accent);
      expect(buttonLabelStyle(tester, 'toolbar-apply').fontWeight,
          FontWeight.w700);

      // SECONDARY: quieter than the primary on EVERY channel the
      // emphasis uses — color, outline and weight.
      expect(buttonOutlineColor(tester, 'toolbar-revert'), theme.colors.border,
          reason: 'Discard keeps the ordinary hairline');
      expect(buttonOutlineWidth(tester, 'toolbar-revert'), 1.0);
      expect(buttonLabelStyle(tester, 'toolbar-revert').color,
          theme.colors.secondaryText);
      expect(buttonLabelStyle(tester, 'toolbar-revert').fontWeight, isNot(
          buttonLabelStyle(tester, 'toolbar-apply').fontWeight));
      expect(
          buttonLabelStyle(tester, 'toolbar-revert').color,
          isNot(buttonLabelStyle(tester, 'toolbar-apply').color),
          reason: 'non-vacuity: the two really look different');

      // NEUTRAL: Validate, Reload, the disclosure and the overflow
      // are exactly the ordinary button.
      for (final neutral in const [
        'toolbar-validate',
        'toolbar-reload',
        'details-technical-toggle',
        'toolbar-tools',
      ]) {
        expect(buttonOutlineColor(tester, neutral), theme.colors.border,
            reason: '$neutral is a neutral command');
        expect(buttonOutlineWidth(tester, neutral), 1.0);
        expect(buttonLabelStyle(tester, neutral).color, theme.colors.fieldText,
            reason: 'a neutral command paints primary text, like every '
                'other button in the library');
        expect(buttonLabelStyle(tester, neutral).fontWeight, isNull,
            reason: 'a neutral command says nothing about weight, so the '
                'shape is the unchanged control style');
      }

      // THE §7 RULE THAT MAKES THIS GROUP DIFFERENT FROM
      // UI-1's: the emphasis above exists while every
      // control is ONE WIDTH. Without this clause the
      // row could satisfy "primary looks heavier" by
      // making Apply bigger, which is exactly what §7 forbids.
      final widths = <double>[
        for (final name in expectedOrder) tester.getSize(key(name)).width
      ];
      expect(widths.toSet(), hasLength(1),
          reason: 'all six controls share one width, so the emphasis above '
              'is carried by colour alone: $widths');
    });

    testWidgets('UI1-EMP-02: the primary action renders the staged '
        'COUNT — "Apply changes (0)" disabled on a clean document, '
        '"Apply changes (2)" enabled and live after staging (the '
        'count-at-zero choice, pinned)', (tester) async {
      final controller = await pumpEditor(tester, stage: const Size(1600, 8000));
      // The pinned choice: the label keeps its shape at 0.
      expect(descendantText(tester, 'toolbar-apply'),
          '${AisetEditorStrings.actionApplyChanges} (0)');
      expect(semanticsEnabled(tester, 'toolbar-apply'), isFalse);
      // The emphasized-but-disabled state: greyed like any other
      // disabled button, so emphasis never overstates availability.
      expect(buttonOutlineColor(tester, 'toolbar-apply'),
          AisetTheme.of(tester.element(key('toolbar-apply'))).colors.disabledText);

      await controller.stageOperation(const AisetOperation(
          kind: AisetOperationKind.set, path: '/ui/volume', valueText: '7'));
      await settle(tester);
      expect(descendantText(tester, 'toolbar-apply'),
          '${AisetEditorStrings.actionApplyChanges} (1)');
      await controller.stageOperation(const AisetOperation(
          kind: AisetOperationKind.remove, path: '/ui/voice'));
      await settle(tester);
      expect(descendantText(tester, 'toolbar-apply'),
          '${AisetEditorStrings.actionApplyChanges} (2)',
          reason: 'N is the controller draft size, not chrome text');
      expect(semanticsEnabled(tester, 'toolbar-apply'), isTrue);

      // Discarding drops the draft and the count with it.
      expect(descendantText(tester, 'toolbar-revert'),
          AisetEditorStrings.actionDiscard);
      await tester.tap(key('toolbar-revert'), warnIfMissed: false);
      await settle(tester);
      expect(controller.isDirty, isFalse);
      expect(descendantText(tester, 'toolbar-apply'),
          '${AisetEditorStrings.actionApplyChanges} (0)');
      expect(semanticsEnabled(tester, 'toolbar-apply'), isFalse);
    });

    // The retired `toolbar-document` overflow's CONTENT,
    // retargeted to where §7 put it. UI1-DOC-01's
    // meaning is "the raw source view is reachable, always
    // enabled, and labelled by its ARB resource":
    // it now lives in the one `Tools…` menu next to the four
    // operations, and Reload has LEFT the overflow
    // entirely (§6/R4), so the pair this case used to pin
    // is split across two surfaces - both asserted here.
    testWidgets('UI1-DOC-01: the Source command is reachable from the Tools… '
        'menu, always enabled and labelled by actionShowSource, '
        'while Reload is a primary control of the run (§6/§7)',
        (tester) async {
      await pumpEditor(tester, stage: const Size(1600, 8000));
      // §7 retired the `toolbar-document` BUTTON and
      // with it the `sectionDocumentTools`/`hintDocumentTools`
      // pair it painted. The keys are reported as
      // dead ARB candidates rather than deleted here
      // (deleting them would move the 261 parity gate and must
      // stay one atomic ARB chore).
      expect(key('document-menu'), findsNothing,
          reason: 'the inline document-tools list is retired (§7)');

      expect(ToolsMenu.list(), findsNothing, reason: 'closed by default');
      await openOverflow(tester);
      expect(ToolsMenu.list(), findsOneWidget);

      // Source: present, enabled, labelled, hinted.
      expect(ToolsMenu.entry(tester, 'toolbar-source'), findsOneWidget);
      expect(ToolsMenu.entryLabel(tester, 'toolbar-source'),
          AisetEditorStrings.actionShowSource);
      expect(ToolsMenu.entrySemantics(tester, 'toolbar-source'),
          AisetEditorStrings.hintSourceToggle,
          reason: 'the entry publishes its shipped hint (amendment '
              '40), unchanged by the move');
      expect(ToolsMenu.entryEnabled(tester, 'toolbar-source'), isTrue,
          reason: 'Source stays an always-enabled read command');
      // §B's four operations share the list now, so the
      // old "heading + Source + Reload" three-child
      // `Column` is replaced by the §7 five-entry list.
      expect(ToolsMenu.entryKeys.length, 5,
          reason: '§7: Source · Export · Import · Doctor · Last known good');
      // Reload is NOT in the list; it is a primary control (§6).
      expect(
          find
              .descendant(
                  of: ToolsMenu.list(),
                  matching: find.text(AisetEditorStrings.actionReload))
              .evaluate()
              .length,
          0,
          reason: 'Reload left the overflow for the primary row (§7)');
      expect(key('toolbar-reload'), findsOneWidget);
      expect(descendantText(tester, 'toolbar-reload'),
          AisetEditorStrings.actionReload);
      expect(semanticsLabel(tester, 'toolbar-reload'),
          AisetEditorStrings.hintReload,
          reason: 'and it keeps the hint the old entry published');
      expect(tester.takeException(), isNull);
    });

    // UI1-DOC-02 pinned that the TWO overflows are
    // INDEPENDENT (opening one neither opens nor closes the other)
    // and that the operations list keeps exactly its four
    // entries. §7 leaves ONE overflow, so the
    // independence clause becomes a
    // single-menu toggle clause, and the
    // "four entries untouched" clause becomes "the five §7
    // entries, with the four §B operations intact".
    testWidgets('UI1-DOC-02: the Tools… list toggles under its own button '
        'and holds the §B operations intact (§7: one overflow, so the '
        'retired two-overflow independence becomes a single-list '
        'toggle)', (tester) async {
      await pumpEditor(tester, stage: const Size(1600, 8000));
      await openOverflow(tester);
      expect(ToolsMenu.list(), findsOneWidget);

      // Re-tap: toggles closed.
      await tester.tap(key('toolbar-tools'), warnIfMissed: false);
      await settle(tester);
      expect(ToolsMenu.list(), findsNothing,
          reason: 'the same tap that opens can also close');

      // Re-open and close through the OUTSIDE tap,
      // which is the seam's own dismissal path.
      await openOverflow(tester);
      expect(ToolsMenu.list(), findsOneWidget);
      await ToolsMenu.dismiss(tester);
      expect(ToolsMenu.list(), findsNothing,
          reason: 'the scrim/barrier is the outside close (§D0 '
              'successor)');

      // The list keeps exactly the §7 entries and their
      // shipped keys: §B's four operations, unchanged, plus Source.
      await openOverflow(tester);
      for (final entryKey in kEntryKeys) {
        expect(ToolsMenu.entry(tester, entryKey), findsOneWidget,
            reason: '$entryKey is still an entry with its own key (§B '
                'contents untouched by §7)');
      }
      expect(ToolsMenu.entry(tester, 'toolbar-source'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await ToolsMenu.dismiss(tester);
    });

    testWidgets('UI1-DOC-03: the dirty chip stays a separate Wrap '
        'child after the emphasis change (VISUAL row 1 keeps the badge)',
        (tester) async {
      final controller = await pumpEditor(tester, stage: const Size(1600, 8000));
      expect(key('toolbar-dirty'), findsNothing);
      await controller.stageOperation(const AisetOperation(
          kind: AisetOperationKind.set, path: '/ui/volume', valueText: '3'));
      await settle(tester);
      // The first-time-user path: change a value, SEE the unsaved
      // state, and act on it from the top level alone — no
      // technical panel.
      expect(key('toolbar-dirty'), findsOneWidget);
      expect(semanticsEnabled(tester, 'toolbar-apply'), isTrue);
      expect(semanticsEnabled(tester, 'toolbar-revert'), isTrue);
      await tester.tap(key('toolbar-revert'), warnIfMissed: false);
      await settle(tester);
      expect(key('toolbar-dirty'), findsNothing,
          reason: 'Discard drops the draft and the badge with it');
      expect(controller.isDirty, isFalse);
    });
  });

  // -- A: the shared panel scaffold ------------------------------------------

  group('the shared panel scaffold (UI-1 §A)', () {
    testWidgets('UI1-PNL-01: renders NOTHING when visible=false and title '
        '+ body + close affordance when visible=true, in a BARE tree with '
        'no MaterialApp/Scaffold/Navigator ancestor (the §A/§D0 '
        'bare-tree contract)', (tester) async {
      var closed = 0;
      Widget panel({required bool visible}) => AisetEditorPanel(
            titleText: AisetEditorStrings.titleSourceSection,
            visible: visible,
            onClose: visible ? () => closed++ : null,
            body: const Text('the panel body',
                key: ValueKey<String>('panel-body-sentinel')),
          );

      // Hidden: renders nothing.
      await tester.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: panel(visible: false),
      ));
      expect(key('panel'), findsNothing);
      expect(key('panel-title'), findsNothing);
      expect(key('panel-body-sentinel'), findsNothing,
          reason: 'a hidden panel renders no box, no title, no body, no '
              'close (§A: "renders NOTHING when !visible")');
      expect(key('panel-close'), findsNothing);

      // Visible: renders title/body/close.
      await tester.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: panel(visible: true),
      ));
      expect(key('panel'), findsOneWidget);
      expect(key('panel-title'), findsOneWidget);
      expect(key('panel-body-sentinel'), findsOneWidget);
      expect(key('panel-close'), findsOneWidget);
      // The §A "no MaterialApp/Scaffold/Navigator" contract.
      expect(find.ancestor(of: key('panel'), matching: find.byType(MaterialApp)),
          findsNothing);
      expect(find.ancestor(of: key('panel'), matching: find.byType(Scaffold)),
          findsNothing);
      expect(find.ancestor(of: key('panel'), matching: find.byType(Navigator)),
          findsNothing);
      expect(tester.takeException(), isNull,
          reason: 'the scaffold is bare-renderable: it needs no MaterialApp, '
              'no Scaffold, no Navigator, no Overlay (the §D0 '
              'amendment-16 contract)');

      // The Close button fires the callback (label = panelClose resource).
      expect(descendantText(tester, 'panel-close'), AisetEditorStrings.panelClose,
          reason: 'the shared close affordance label comes from the ARB (§C)');
      await tester.tap(key('panel-close'), warnIfMissed: false);
      await tester.pump();
      expect(closed, 1);
    });

    testWidgets('UI1-PNL-02: the height is capped at min(40% viewport, '
        '600px); the content scrolls inside the cap at a narrow width '
        '(§A "bounded, self-scrolling"; §D0 fluid reflow on 360/1600)',
        (tester) async {
      // The formula, pinned directly.
      expect(AisetEditorPanel.heightForViewport(1000), 400,
          reason: '1000px viewport -> 40% = 400px');
      expect(AisetEditorPanel.heightForViewport(1600), 600,
          reason: 'the 600px absolute cap governs once 40% > 600');
      expect(AisetEditorPanel.heightForViewport(null), 600,
          reason: 'no MediaQuery -> the absolute cap');
      expect(AisetEditorPanel.heightForViewport(1200), 480);

      tester.view.physicalSize = const Size(360, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      // The §A placement exactly: the panel is a body-slot
      // child of a stretched Column inside the editor's own
      // vertical scroll view (where the incoming
      // height is UNBOUNDED and the panel's ConstrainedBox is
      // what bounds it to 40%/600). A
      // tall column the bounded box must scroll inside.
      Widget body() => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [for (var i = 0; i < 40; i++) Text('line $i')],
          );
      await tester.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: const MediaQueryData(size: Size(360, 1000)),
          child: SingleChildScrollView(
            child: Column(
              key: const ValueKey<String>('host-slot'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('toolbar'),
                AisetEditorPanel(
                  titleText: 'report',
                  visible: true,
                  body: body(),
                ),
                const Text('tree'),
              ],
            ),
          ),
        ),
      ));
      await tester.pump();
      final box = tester.getRect(key('panel'));
      expect(box.height, lessThanOrEqualTo(400 + 0.01),
          reason: 'a 1000px viewport caps the panel at 40% (400px) even '
              'though the body wants ~40x the height');
      expect(box.width, lessThanOrEqualTo(360 + 0.01),
          reason: 'a 360px-wide panel fits the narrow surface (§D0)');
      // The body scrolls to reach the last line.
      expect(key('panel-scroll'), findsOneWidget);
      await tester.drag(key('panel-scroll'), const Offset(0, -3000));
      await tester.pump();
      expect(find.text('line 39'), findsOneWidget,
          reason: 'the panel scrolls to its content instead of '
              'expanding past its bounded height (§A)');
    });

    testWidgets('UI1-PNL-03: the panel uses the theme paint, never a '
        'hard-coded Color (the amendment-47/48.1 R5 contract: '
        'the border resolves through the ambient ColorScheme.outline; '
        'the title color through ColorScheme.onSurface)',
        (tester) async {
      final customBorder = const Color(0xFF123456);
      final customText = const Color(0xFFABCDEF);
      final scheme = ColorScheme.fromSeed(seedColor: customBorder)
          .copyWith(outline: customBorder, onSurface: customText);
      await tester.pumpWidget(
        Theme(
          data: ThemeData.from(colorScheme: scheme),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: MediaQuery(
              data: const MediaQueryData(size: Size(360, 1000)),
              child: AisetEditorPanel(
                titleText: 'Doctor',
                visible: true,
                onClose: () {},
                body: const Text('report'),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      // The panel's OWN `DecoratedBox` is the theme
      // border site (§A: "It uses AisetTheme.of(context).colors for
      // border/text/background — NO hard-coded Colors.*").
      // Under R5 (theme_resolve.dart), the standard
      // roles resolve through the ambient ColorScheme, so the
      // customBorder is what the panel paints.
      final decorated = tester.widget<DecoratedBox>(find
          .descendant(of: key('panel'), matching: find.byType(DecoratedBox))
          .first);
      final border = (decorated.decoration as BoxDecoration).border! as Border;
      expect(border.top.color, customBorder,
          reason: 'the scaffold border resolves through the ambient '
              'ColorScheme.outline (paint.border = scheme.outline), '
              'NOT a hardcoded Colors.grey');
      // The title color is the theme primaryText role.
      expect(tester.widget<Text>(key('panel-title')).style!.color, customText,
          reason: 'the title Text carries the theme onSurface color '
              '(paint.primaryText), not a literal grey');
      expect(tester.takeException(), isNull);
    });

    testWidgets('UI1-PNL-04: the scaffold works INSIDE the editor '
        'body-slot pattern (a bounded, self-scrolling '
        'section between the toolbar and the tree, per §A/§D0)',
        (tester) async {
      // The scaffold's role: it stacks as
      // a body-row child, exactly as _SourcePanel does. It does NOT
      // replace or move the 4d Source panel in UI-1. So the pinned
      // shape is: it is a Widget, safe as a Column child.
      await tester.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: const MediaQueryData(size: Size(1200, 1000)),
          child: Column(
            key: const ValueKey<String>('host-column'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('toolbar'),
              AisetEditorPanel(
                titleText: 'a panel',
                visible: true,
                body: const Text('the report body'),
              ),
              const Text('the tree'),
            ],
          ),
        ),
      ));
      await tester.pump();
      // The panel is BETWEEN the "toolbar" and "the tree"
      // markers, exactly the §A "AFTER the toolbar and BEFORE
      // the tree viewport" placement.
      final panelTop = tester.getRect(key('panel')).top;
      final toolbarBottom = tester.getRect(find.text('toolbar')).bottom;
      final treeTop = tester.getRect(find.text('the tree')).top;
      expect(panelTop, greaterThanOrEqualTo(toolbarBottom - 0.5),
          reason: 'the panel renders AFTER the toolbar (§A)');
      expect(treeTop, greaterThanOrEqualTo(tester.getRect(key('panel')).bottom - 0.5),
          reason: 'the panel renders BEFORE the tree (§A); it does '
              'not push the tree off-stage');
    });
  });

  // -- 7: the existing Source panel is unchanged ----------------------

  group('the 4d Source panel is unchanged (UI-1 §E)', () {
    // §E's promise, retargeted to §7: the 4d Source PANEL
    // is unchanged in body, placement and the
    // close-drops-buffer rule. Only the ENTRY
    // POINT moved - from the retired
    // `toolbar-document` overflow into the one
    // `Tools…` menu - and §A's "UI-1 does not
    // move the Source panel into the shared scaffold" still holds.
    testWidgets('UI1-SRC-01: Source still opens from the Tools… menu, fetches '
        'the lossless body, and closes; the scaffold does NOT move or '
        'replace the 4d panel; the commands stay independent',
        (tester) async {
      await pumpEditor(tester);
      expect(key('source-panel'), findsNothing);
      // §7: Source is reached through the ONE
      // `toolbar-tools` menu; selecting it closes the menu.
      await openDocumentTools(tester);
      expect(ToolsMenu.list(), findsOneWidget,
          reason: 'precondition: the menu is mounted, so the tap below is a '
              'real entry selection');
      await tester.tap(ToolsMenu.entry(tester, 'toolbar-source'),
          warnIfMissed: false);
      await settle(tester);
      expect(ToolsMenu.list(), findsNothing,
          reason: 'an enabled entry closes its menu (§D0 shape)');
      expect(key('source-panel'), findsOneWidget,
          reason: 'the 4d source panel still mounts in the body slot '
              '(§A: "must NOT move")');
      expect(
          tester.widget<EditableText>(key('source-body')).controller.text,
          kSixLeafDocument,
          reason: 'the fetch is unchanged: the lossless source verbatim, '
              'comment included (the 4d contract intact)');
      // §A: the shared scaffold is not used by Source,
      // so `panel` is absent while the source panel is up.
      expect(key('panel'), findsNothing,
          reason: 'the shared scaffold does NOT replace or wrap the '
              '4d source panel in UI-1 (it must NOT move)');
      // The independence clause of §E, in its
      // §7 form: opening Source did not
      // leave any OTHER operation panel mounted.
      expect(key('doctor-panel'), findsNothing,
          reason: 'Source answers alone; the four operations stayed '
              'entries and ran nothing');
      // And Source is a TOGGLE: selecting it again drops the
      // panel and its buffer with it (4d rule).
      await openDocumentTools(tester);
      await tester.tap(ToolsMenu.entry(tester, 'toolbar-source'),
          warnIfMissed: false);
      await tester.pump();
      await settle(tester);
      expect(key('source-panel'), findsNothing,
          reason: 'the close-drops-buffer rule is intact');
      expect(tester.takeException(), isNull);
    });
  });

  // -- 8: the ARB skeleton parity (UI-1 §C) -----------------------------------

  group('the ARB skeleton is the real resource table (UI-1 §C)', () {
    test('UI1-ARB-01: the .arb table, the generated getters and the goldens '
        'agree on every key, and the count is 261 (132 baseline + 11 UI-1 + 10 UI-2a + 21 UI-2b + 13 UI-3 '
        '+ 27 UI-4a + 14 UI-5 + 4 import-review row-3 keys '
        '(importActionMerge, importSecretsOutcome, importShowDetails, importHideDetails) '
        '+ 4 toolbar-emphasis keys '
        '(actionApplyChanges, actionDiscard, sectionDocumentTools, hintDocumentTools) '
        '+ 3 technical-details keys (detailsTechnicalShow, detailsTechnicalHide, '
        'hintTechnicalDetails) '
        '+ 2 copy-affordance keys (glyphCopy, copyAll, `proposal_ui_update1.md` \u00a73) '
        '+ 8 editable-raw-source keys (actionEdit, hintEdit, hintEditDisabled, '
        'actionSave, hintSave, hintSourceValidate, hintSourceCancel, '
        'sourceDirtyGuard, `proposal_ui_update1.md` \u00a78) '
        '+ 12 view-command keys (actionExpandAll, hintExpandAll, '
        'glyphExpandAll, actionCollapseAll, hintCollapseAll, glyphCollapseAll, '
        'actionShowAbsent, actionHideAbsent, hintShowAbsent, '
        'actionValuesAsText, actionValuesAsTree, hintValuesAsText, '
        'report1/AISET-3 + report2/AISET-6 + amendment 15, ruling '
        '`SPEC_.md` icon-only quick buttons))', () {
      final chrome = lookupAppLocalizations(const Locale('en'));
      // Text-identity for the 11 UI-1 keys + the 4 toolbar-emphasis
      // keys + the 3 technical-details keys (the same shape the
      // 132-key test uses; the pre-existing tests still hold).
      final mismatches = <String>[
        if (chrome.actionOperations != AisetEditorStrings.actionOperations)
          'actionOperations',
        if (chrome.hintOperations != AisetEditorStrings.hintOperations)
          'hintOperations',
        if (chrome.actionImport != AisetEditorStrings.actionImport)
          'actionImport',
        if (chrome.hintImportDisabled != AisetEditorStrings.hintImportDisabled)
          'hintImportDisabled',
        if (chrome.actionExport != AisetEditorStrings.actionExport)
          'actionExport',
        if (chrome.hintExportDisabled != AisetEditorStrings.hintExportDisabled)
          'hintExportDisabled',
        if (chrome.actionDoctor != AisetEditorStrings.actionDoctor)
          'actionDoctor',
        if (chrome.hintDoctorDisabled != AisetEditorStrings.hintDoctorDisabled)
          'hintDoctorDisabled',
        if (chrome.actionLkg != AisetEditorStrings.actionLkg) 'actionLkg',
        if (chrome.hintLkgDisabled != AisetEditorStrings.hintLkgDisabled)
          'hintLkgDisabled',
        if (chrome.panelClose != AisetEditorStrings.panelClose) 'panelClose',
        if (chrome.actionApplyChanges != AisetEditorStrings.actionApplyChanges)
          'actionApplyChanges',
        if (chrome.actionDiscard != AisetEditorStrings.actionDiscard)
          'actionDiscard',
        if (chrome.sectionDocumentTools !=
            AisetEditorStrings.sectionDocumentTools)
          'sectionDocumentTools',
        if (chrome.hintDocumentTools != AisetEditorStrings.hintDocumentTools)
          'hintDocumentTools',
        if (chrome.detailsTechnicalShow !=
            AisetEditorStrings.detailsTechnicalShow)
          'detailsTechnicalShow',
        if (chrome.detailsTechnicalHide !=
            AisetEditorStrings.detailsTechnicalHide)
          'detailsTechnicalHide',
        if (chrome.hintTechnicalDetails !=
            AisetEditorStrings.hintTechnicalDetails)
          'hintTechnicalDetails',
        // ui-r3: the editable raw source commands (§8). The values are
        // pinned as well as the names, so a golden that renames
        // itself without renaming the resource cannot pass.
        if (chrome.actionEdit != AisetEditorStrings.actionEdit) 'actionEdit',
        if (chrome.hintEdit != AisetEditorStrings.hintEdit) 'hintEdit',
        if (chrome.hintEditDisabled != AisetEditorStrings.hintEditDisabled)
          'hintEditDisabled',
        if (chrome.actionSave != AisetEditorStrings.actionSave) 'actionSave',
        if (chrome.hintSave != AisetEditorStrings.hintSave) 'hintSave',
        if (chrome.hintSourceValidate !=
            AisetEditorStrings.hintSourceValidate)
          'hintSourceValidate',
        if (chrome.hintSourceCancel != AisetEditorStrings.hintSourceCancel)
          'hintSourceCancel',
        if (chrome.sourceDirtyGuard != AisetEditorStrings.sourceDirtyGuard)
          'sourceDirtyGuard',
        if (chrome.actionExpandAll != AisetEditorStrings.actionExpandAll)
          'actionExpandAll',
        if (chrome.hintExpandAll != AisetEditorStrings.hintExpandAll)
          'hintExpandAll',
        if (chrome.glyphExpandAll != AisetEditorStrings.glyphExpandAll)
          'glyphExpandAll',
        if (chrome.actionCollapseAll != AisetEditorStrings.actionCollapseAll)
          'actionCollapseAll',
        if (chrome.hintCollapseAll != AisetEditorStrings.hintCollapseAll)
          'hintCollapseAll',
        if (chrome.glyphCollapseAll != AisetEditorStrings.glyphCollapseAll)
          'glyphCollapseAll',
        if (chrome.actionShowAbsent != AisetEditorStrings.actionShowAbsent)
          'actionShowAbsent',
        if (chrome.actionHideAbsent != AisetEditorStrings.actionHideAbsent)
          'actionHideAbsent',
        if (chrome.hintShowAbsent != AisetEditorStrings.hintShowAbsent)
          'hintShowAbsent',
        if (chrome.actionValuesAsText != AisetEditorStrings.actionValuesAsText)
          'actionValuesAsText',
        if (chrome.actionValuesAsTree != AisetEditorStrings.actionValuesAsTree)
          'actionValuesAsTree',
        if (chrome.hintValuesAsText != AisetEditorStrings.hintValuesAsText)
          'hintValuesAsText',
      ];
      expect(mismatches, isEmpty,
          reason: 'the new goldens equal the generated AppLocalizations');

      // The count and the parity between the ARB, the generated
      // getters and the goldens, derived from the files themselves.
      final arb = File('lib/l10n/app_en.arb').readAsStringSync();
      final arbKeys = RegExp(r'^  "([^@"][^"]*)"\s*:', multiLine: true)
          .allMatches(arb)
          .map((m) => m.group(1)!)
          .toSet();
      final generated =
          File('lib/l10n/app_localizations.dart').readAsStringSync();
      final getters = RegExp(r'\bString get (\w+)')
          .allMatches(generated)
          .map((m) => m.group(1)!)
          .toSet();
      // The golden-file regex: every `static const String name = ...`
      // (the goldens class is a flat `static const String` table).
      final goldenSrc =
          File('test/test_utils/l10n_goldens.dart').readAsStringSync();
      final goldenNames = RegExp(r'\bstatic const String (\w+)\b')
          .allMatches(goldenSrc)
          .map((m) => m.group(1)!)
          .toSet();

      expect(arbKeys.length, 261,
          reason: 'the ARB carries 132+11+10+21+13+27+14+4+4+3+2+8+12 keys');
      expect(getters.length, 261,
          reason: 'the generated class carries 261 getters');
      expect(getters, equals(arbKeys),
          reason: 'every ARB key has a getter and no getter '
              'exists without an ARB entry');
      expect(goldenNames.length, 261,
          reason: 'the goldens table carries 261 keys');
      expect(goldenNames, equals(arbKeys),
          reason: 'the parity table names exactly the ARB keys');
    });

    test('UI1-ARB-02: the UI-1 + UI-5 ARB keys exist and each has the '
        'expected `@`-metadata description (the amendment-40 rule '
        'that every resource names itself)', () {
      const kNewKeys = {
        'actionOperations',
        'hintOperations',
        'actionImport',
        'hintImportDisabled',
        'actionExport',
        'hintExportDisabled',
        'actionDoctor',
        'hintDoctorDisabled',
        'actionLkg',
        'hintLkgDisabled',
        'panelClose',
        // Slice UI-5 (the LKG panel) adds these 14; each must
        // carry a @-description too (amendment 40).
        'hintLkg',
        'lkgTitle',
        'lkgLoading',
        'lkgOutcomeRecovered',
        'lkgRecoveredNote',
        'lkgOnRecoveredCopy',
        'lkgRevisionLabel',
        'lkgUseAsImport',
        'lkgOutcomeAbsent',
        'lkgOutcomeUnavailable',
        'lkgOutcomeAllInvalid',
        'lkgOutcomeStorageError',
        'lkgCurrentUntouched',
        'lkgRetry',
        // `proposal_1.md` VISUAL row 1 (toolbar emphasis)
        // adds these 4; each must carry a @-description too.
        'actionApplyChanges',
        'actionDiscard',
        'sectionDocumentTools',
        'hintDocumentTools',
        // `proposal_1.md` VISUAL row 2 (the global technical-details
        // disclosure) adds these 3; each must carry a
        // @-description too (amendment 40).
        'detailsTechnicalShow',
        'detailsTechnicalHide',
        'hintTechnicalDetails',
      };
      final arb = File('lib/l10n/app_en.arb').readAsStringSync();
      for (final k in kNewKeys) {
        // The value line and the `@`-description line.
        expect(RegExp('"$k"\\s*:').hasMatch(arb), isTrue,
            reason: 'the ARB defines "$k"');
        expect(RegExp('"@$k"\\s*:\\s*\\{[^}]*"description"').hasMatch(arb),
            isTrue,
            reason: '"$k" carries a @-description (amendment 40 '
                'requires every resource to explain itself)');
      }
    });
  });
}
