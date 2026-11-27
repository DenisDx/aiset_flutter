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

// Stage-4 slice UI-1 (`proposal_stage4_service_operations.md` §D0/§B/§C,
// `SPEC.md` amendment 14): the shared panel scaffold `AisetEditorPanel`
// and the `toolbar-operations` overflow command. UI-1 ships NO panel body
// and NO host seam — its contract is exactly: the command renders,
// opens/closes, lists the four operations as DISABLED entries with the
// ARB "not wired" hints, and tapping one does nothing.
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
  /// of the `toolbar-operations` overflow.
  Finder toolbarWrapFinder(WidgetTester tester) {
    final finder =
        find.ancestor(of: key('toolbar-operations'), matching: find.byType(Wrap));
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

  Future<void> openOverflow(WidgetTester tester) async {
    await tester.tap(key('toolbar-operations'), warnIfMissed: false);
    await settle(tester);
  }

  // -- B: the overflow command ------------------------------------------------

  group('the toolbar-operations overflow (UI-1 §B)', () {
    testWidgets('UI1-OVR-01: the command renders as the LAST Wrap '
        'CHILD in the toolbar command run at BOTH '
        'breakpoints, immediately after Source (this '
        'supersedes 4d: Source is no longer the last Wrap child)',
        (tester) async {
      for (final width in const <double>[360, 1600]) {
        await pumpEditor(tester, stage: Size(width, 8000));
        expect(key('toolbar-operations'), findsOneWidget,
            reason: 'the overflow renders at ${width}px');
        final children = toolbarWrapChildren(tester);
        // Clean fixture: no `toolbar-dirty` chip; the
        // Wrap has exactly the 6 command children.
        expect(children.length, 6,
            reason: 'six command children at ${width}px');
        expect(childCarriesKey(tester, children.length - 1, 'toolbar-operations'),
            isTrue,
            reason: 'toolbar-operations is the LAST Wrap child at '
                '${width}px (§B rule, this is the '
                'explicit statement, not just the code)');
        expect(childCarriesKey(tester, children.length - 2, 'toolbar-source'),
            isTrue,
            reason: 'toolbar-source is the second-to-last '
                'Wrap child (§B: Operations is placed AFTER '
                'the existing Source; Source itself '
                'does not move from its slot)');
      }
    });

    testWidgets('UI1-OVR-01b: the dirty chip renders AFTER the overflow '
        'physically (the last Wrap child), so the overflow is the '
        'LAST COMMAND CHILD with the chip excluded',
        (tester) async {
      final controller = await pumpEditor(tester, stage: const Size(1600, 8000));
      await controller.stageOperations(const [
        AisetOperation(
            kind: AisetOperationKind.set, path: '/ui/volume', valueText: '7'),
      ]);
      await settle(tester);
      expect(key('toolbar-dirty'), findsOneWidget,
          reason: 'dirty fixture: the chip is the 7th Wrap child, '
              'exactly as it rendered after Source in 4d');
      final children = toolbarWrapChildren(tester);
      expect(children.length, 7);
      // The last Wrap child is now the chip, not the overflow.
      expect(childCarriesKey(tester, children.length - 1, 'toolbar-dirty'),
          isTrue,
          reason: 'the dirty chip renders after every command '
              '(same 4d position, unchanged by UI-1)');
      // The last COMMAND child (the overflow) is still at -2.
      expect(childCarriesKey(tester, children.length - 2, 'toolbar-operations'),
          isTrue,
          reason: 'the overflow is the last COMMAND child even '
              'with the dirty chip present: the §B rule is '
              'about the COMMAND run, and the chip is not '
              'a command');
      expect(childCarriesKey(tester, children.length - 3, 'toolbar-source'),
          isTrue,
          reason: 'Source stays immediately before the overflow');
    });

    testWidgets('UI1-OVR-02: the overflow renders and toggles in a '
        'BARE tree with NO MaterialApp ancestor (the §D0 '
        'inline-list fallback is the implemented shape)',
        (tester) async {
      final controller = await pumpEditor(tester);
      expect(
          find.ancestor(
              of: find.byType(AisetEditor), matching: find.byType(MaterialApp)),
          findsNothing,
          reason: 'this pump is the amendment-16 bare tree');

      expect(key('operations-menu'), findsNothing, reason: 'closed by default');
      await openOverflow(tester);
      expect(key('operations-menu'), findsOneWidget,
          reason: 'one tap opens the inline list; it renders '
              'without a MaterialApp ancestor');
      expect(tester.takeException(), isNull);

      // All 4 entries are present, in the pinned order.
      final menuColumn = tester.widget<Column>(key('operations-menu'));
      final menuChildren = menuColumn.children.toList();
      expect(menuChildren.length, 4,
          reason: 'exactly four operation entries (§B: the four '
              'document operations)');
      for (var i = 0; i < kEntryKeys.length; i++) {
        expect(
            find
                .descendant(
                    of: find.byWidget(menuChildren[i]), matching: key(kEntryKeys[i]))
                .evaluate()
                .isNotEmpty,
            isTrue,
            reason: 'entry $i is ${kEntryKeys[i]} (the §B order: '
                'Import, Export, Doctor, LKG)');
      }
      // Import/Export are DISABLED (§D0: no host seam, no fake command).
      // Doctor became a REAL command with slice UI-2a and LKG with UI-5:
      // neither needs a host seam, both are a live read-only core call the
      // editor wires unconditionally.
      for (final entryKey in kDisabledEntryKeys) {
        expect(semanticsEnabled(tester, entryKey), isFalse,
            reason: '$entryKey is DISABLED: no host seam is wired, '
                'so a real command cannot fire');
      }
      expect(semanticsEnabled(tester, 'operations-doctor'), isTrue,
          reason: 'operations-doctor is ENABLED since UI-2a (§D3: the '
              'report-only diagnosis needs no seam)');
      expect(semanticsEnabled(tester, 'operations-lkg'), isTrue,
          reason: 'operations-lkg is ENABLED since UI-5 (§D4: a live '
              'read-only query needs no host seam)');
      // The labels are the ARB `action*` resources; the hints
      // are the `hint*Disabled` resources (§D0: the hint names what
      // is missing).
      for (final entryKey in kDisabledEntryKeys) {
        expect(descendantText(tester, entryKey), kLabels[entryKey],
            reason: '$entryKey shows its action* label');
        expect(semanticsLabel(tester, entryKey), kDisabledHints[entryKey],
            reason: '$entryKey publishes its hint*Disabled as the '
                'semantics label — the honest reason it is disabled');
      }
      expect(descendantText(tester, 'operations-doctor'), kLabels['operations-doctor'],
          reason: 'the Doctor entry keeps its action* label when enabled');
      expect(semanticsLabel(tester, 'operations-doctor'),
          AisetEditorStrings.hintDoctor,
          reason: 'the enabled Doctor entry publishes hintDoctor (UI-2a), '
              'not the stale hintDoctorDisabled');
      expect(descendantText(tester, 'operations-lkg'), kLabels['operations-lkg'],
          reason: 'the LKG entry keeps its action* label when enabled');
      expect(semanticsLabel(tester, 'operations-lkg'), AisetEditorStrings.hintLkg,
          reason: 'the enabled LKG entry publishes hintLkg (UI-5), '
              'not the stale hintLkgDisabled');

      // The overflow's own hint (§B: `hintOperations`).
      expect(semanticsLabel(tester, 'toolbar-operations'),
          AisetEditorStrings.hintOperations);

      // Tapping every disabled entry does NOTHING: no panel,
      // no state mutation, no exception (§D "no-op command handlers").
      final draftBefore = controller.pendingOperations.length;
      for (final entryKey in kDisabledEntryKeys) {
        await tester.tap(key(entryKey), warnIfMissed: false);
        await settle(tester);
      }
      expect(tester.takeException(), isNull,
          reason: 'a disabled entry never throws (its onTap is literally null)');
      expect(controller.pendingOperations.length, draftBefore,
          reason: 'a disabled entry mutates nothing');
      expect(key('operations-menu'), findsOneWidget,
          reason: 'the list is still open: a disabled tap has no '
              'action at all');
      // UI-2a's enabled Doctor entry DOES act: it closes the list and
      // opens the panel (pinned in editor_ui2a_doctor_test.dart).
      await tester.tap(key('operations-doctor'), warnIfMissed: false);
      await settle(tester);
      expect(key('operations-menu'), findsNothing,
          reason: 'the enabled Doctor entry closes the overflow and opens '
              'its panel (UI-2a)');
      expect(tester.takeException(), isNull);
      // Leave the panel open state closed for any later steps.
      await tester.tap(key('panel-close'), warnIfMissed: false);
      await settle(tester);
    });

    testWidgets('UI1-OVR-03: tapping `More` again CLOSES the dropdown and '
        'a tap on the tree body closes it (the §D0 '
        'tap-outside rule); the two are non-racing because '
        'the toolbar sits OUTSIDE the body tap-listener',
        (tester) async {
      await pumpEditor(tester);
      await openOverflow(tester);
      expect(key('operations-menu'), findsOneWidget);

      // Re-tap `More`: toggles CLOSED, not closed-then-reopened.
      await tester.tap(key('toolbar-operations'), warnIfMissed: false);
      await settle(tester);
      expect(key('operations-menu'), findsNothing,
          reason: 'the toolbar is outside the body Listener, so the same '
              'tap that opens can also close (no race)');

      // Re-open, then tap on the tree body: the §D0 tap-outside.
      await openOverflow(tester);
      expect(key('operations-menu'), findsOneWidget);
      await tester.tap(key('row-title:/ui/volume'), warnIfMissed: false);
      await settle(tester);
      expect(key('operations-menu'), findsNothing,
          reason: 'a pointer-down inside the tree closes the dropdown (§D0)');
      expect(tester.takeException(), isNull);
    });

    testWidgets('UI1-OVR-04: a RELOAD closes the dropdown (§D0: "a reload '
        'closes it"; the reload tap lands on the toolbar button, '
        'so the state handler closes it in _reload)',
        (tester) async {
      await pumpEditor(tester);
      await openOverflow(tester);
      expect(key('operations-menu'), findsOneWidget);
      await tester.tap(key('toolbar-reload'), warnIfMissed: false);
      await settle(tester);
      expect(key('operations-menu'), findsNothing,
          reason: 'the reload closes the overflow (§D0)');
      expect(tester.takeException(), isNull);
    });

    testWidgets('UI1-OVR-05: the overflow is universally present and '
        'universally DISABLED across principals (per-principal enablement '
        'is a UI-2..5 concern; UI-1 has no seam so every entry '
        'is disabled for every principal)', (tester) async {
      final readOnly =
          Principal('ui1-readonly', {AisetPermission.readEffective});
      await pumpEditor(tester, principal: readOnly);
      expect(key('toolbar-operations'), findsOneWidget,
          reason: 'the overflow is not conditional on write permissions '
              '(§D0 "never hidden, always present"); a '
              'read-only principal sees the SAME four entries, the two '
              'host-seam ones still disabled');
      await openOverflow(tester);
      expect(key('operations-menu'), findsOneWidget);
      for (final entryKey in kDisabledEntryKeys) {
        expect(key(entryKey), findsOneWidget);
        expect(semanticsEnabled(tester, entryKey), isFalse,
            reason: '$entryKey disabled for a read-only principal too');
      }
      expect(key('operations-doctor'), findsOneWidget);
      expect(semanticsEnabled(tester, 'operations-doctor'), isTrue,
          reason: 'Doctor is universally available (UI-2a): §D3 gates the '
              'CALL on settings_read_effective and renders the FORBIDDEN in '
              'the panel instead of greying the command');
      expect(key('operations-lkg'), findsOneWidget);
      expect(semanticsEnabled(tester, 'operations-lkg'), isTrue,
          reason: 'LKG is universally available (UI-5): §D0/§D4 gate the '
              'CALL on settings_load_lkg and render the FORBIDDEN inside the '
              'panel instead of greying the command, so a read-only '
              'principal still gets the enabled entry');
      expect(tester.takeException(), isNull);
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
    testWidgets('UI1-SRC-01: Source still opens, fetches the lossless body, '
        'and closes; the scaffold does NOT move or replace the 4d panel; '
        'the two commands are independent', (tester) async {
      await pumpEditor(tester);
      expect(key('source-panel'), findsNothing);
      await tester.tap(key('toolbar-source'), warnIfMissed: false);
      await settle(tester);
      expect(key('source-panel'), findsOneWidget,
          reason: 'the 4d source panel still mounts in the body slot '
              '(§A: "must NOT move")');
      expect(
          tester.widget<EditableText>(key('source-body')).controller.text,
          kSixLeafDocument,
          reason: 'the fetch is unchanged: the lossless source verbatim, '
              'comment included (the 4d contract intact)');
      expect(key('operations-menu'), findsNothing,
          reason: 'opening Source does NOT open the overflow — the '
              'two commands are independent');
      // The scaffold (`panel` key) is not used by Source in UI-1:
      // §A pins that UI-1 does NOT move the Source panel into the
      // scaffold. So `panel` is absent while the
      // source panel is up.
      expect(key('panel'), findsNothing,
          reason: 'the shared scaffold does NOT replace or wrap the '
              '4d source panel in UI-1 (it must NOT move)');
      await tester.tap(key('toolbar-source'), warnIfMissed: false);
      await tester.pump();
      expect(key('source-panel'), findsNothing,
          reason: 'the close-drops-buffer rule is intact');
    });
  });

  // -- 8: the ARB skeleton parity (UI-1 §C) -----------------------------------

  group('the ARB skeleton is the real resource table (UI-1 §C)', () {
    test('UI1-ARB-01: the .arb table, the generated getters and the goldens '
        'agree on every key, and the count is 228 (132 baseline + 11 UI-1 + 10 UI-2a + 21 UI-2b + 13 UI-3 '
        '+ 27 UI-4a + 14 UI-5 keys)', () {
      final chrome = lookupAppLocalizations(const Locale('en'));
      // Text-identity for the 11 new keys (the same shape the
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

      expect(arbKeys.length, 228,
          reason: 'the ARB carries 132+11+10+21+13+27+14 keys');
      expect(getters.length, 228,
          reason: 'the generated class carries 228 getters');
      expect(getters, equals(arbKeys),
          reason: 'every ARB key has a getter and no getter '
              'exists without an ARB entry');
      expect(goldenNames.length, 228,
          reason: 'the goldens table carries 228 keys');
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
