import 'package:aiset_flutter/aiset_flutter.dart'
    show AisetEditor, AisetEditorController, AisetTheme;
import 'package:aiset_flutter/src/widgets/theme_resolve.dart'
    show AisetPaint;
import 'package:aiset_flutter/l10n/app_localizations.dart'
    show AppLocalizations;
import 'package:aiset_flutter/src/widgets/aiset_host_basics.dart'
    show ensureHostBasics;
import 'package:aiset_flutter/src/widgets/chrome_presentation.dart'
    show AisetChrome, AisetChromeMode;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_utils/l10n_goldens.dart';
import 'test_utils/render_fixtures.dart';
import 'test_utils/tools_menu.dart';

// `proposal_ui_update1.md` §7 (round ui-r2b): the toolbar's command run
// is SIX equal-width controls
//
//   Validate . Apply changes (N) . Discard . Reload . Details . Tools...
//
// plus ONE overflow, and the two inline overflow buttons this suite
// family used to address (`toolbar-document`, `toolbar-operations`) are
// GONE. What each case is the authority for:
//
//  * TT-01 the six controls, in order, and the two retired keys absent.
//    UI-3 GROWS THE TOOLBAR, NOT THE RUN: §15's quick squares are
//    a SEPARATE line, so TT-01's six, TT-02/TT-03's equal widths and
//    TT-10/TT-11's wrap arithmetic are UNCHANGED by design — and
//    `U3-ROW-01` in `editor_ui3_view_commands_test.dart` proves the
//    squares are not `Wrap` children. A build that appended them to
//    `_ToolbarRow.controls` would break TT-02/TT-03 HERE, which is
//    the point (the placement ruling is test-enforced).
//  * TT-02/TT-03 EQUAL WIDTH at one width and across the width x
//    text-scalar grid, with an INDEPENDENT natural-width measurement that
//    proves the floor did real work (so the equality cannot be six
//    accidentally-equal labels);
//  * TT-04 emphasis is carried by COLOUR at one identical width;
//  * TT-05/TT-06 `Tools...` opens §7's FIVE entries plus the FOUR
//    view commands of `proposal_ui_update1.md` §15's ui-3 ruling —
//    NINE in the ruling's order — Reload is still NOT one of them, and
//    inside the editor the presentation is FLOATING on both real paths
//    (the theatre for a bare host, the host route under Material chrome).
//    UI-3 RETARGET: the case grew from "exactly the five" to
//    "exactly the nine" BY DERIVATION FROM §15, and every per-command
//    assertion the five carried survives (labels, order witness, and
//    Reload's absence, now asserted against the nine-row
//    list rather than the five-row one). `ToolsMenu.entryKeys`
//    deliberately STILL MEANS §7's five (UI1-DOC-01 pins that count,
//    and §7's five are still exactly five); §15's four are
//    `ToolsMenu.viewEntryKeys` and the whole menu is
//    `ToolsMenu.allEntryKeys`. `ToolsMenu.expectOpen`/`expectClosed`
//    iterate all nine, which makes every caller in
//    the suites this round may not edit STRICTER, never weaker.
//  * TT-07/TT-08/TT-09 the §7 promise, MEASURED: the open menu moves no
//    chrome rect, and dismissing restores the prior geometry
//    pixel-for-pixel; the surface itself is required to be on-screen and
//    anchored, which is what stops a zero-size "popup" from passing;
//  * TT-10/TT-11 the compact-width WRAP with the RIGHT BIAS the user
//    chose (2026-12-09), the order surviving the re-flow, and nothing
//    past the surface even at 180 px;
//  * TT-12/TT-13 the shipped entry keys survive the popup, and the
//    entries are GONE once it is dismissed - asserted DELIBERATELY,
//    because that is correct §7 behaviour and every retargeted suite now
//    depends on it;
//  * TT-14 `Details` keeps its keys, its label flip, its visible
//    contract line, and its effect on the tree.
//
// NO `package:flutter/material.dart` import (the baseline-26 rule,
// `chrome_presentation.dart`'s library doc). The Material-host cases use
// the zero-deprecation idiom `chrome_presentation_seam_test.dart` proves:
// `Localizations(delegates: AppLocalizations.localizationsDelegates) >
// Navigator`, whose `GlobalMaterialLocalizations.delegate` carries the
// `MaterialLocalizations`-TYPED chrome the seam probes for. Menu entries
// are addressed through `test_utils/tools_menu.dart`, which
// resolves the seam's index-keyed rows by their painted ARB LABEL so
// every retargeted assertion still names its own command.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// The suite family's drain: 6 x 60 ms covers the seam's one-frame
  /// mount deferral and its 200 ms transition without a `pumpAndSettle`
  /// timeout against a live route/overlay animation.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  Future<AisetEditorController> pumpEditor(
    WidgetTester tester, {
    required double width,
    required double height,
    double scale = 1.0,
  }) async {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = await openRenderController();
    await tester.pumpWidget(MediaQuery(
      // `fromView`, NEVER a bare `MediaQueryData`: the bare form
      // zeroes `MediaQuery.size`, which caps every operation panel to
      // 0 px and would make the geometry below measure an artifact.
      data: MediaQueryData.fromView(tester.view)
          .copyWith(textScaler: TextScaler.linear(scale)),
      child: AisetEditor(controller: controller),
    ));
    await tester.pump();
    await settle(tester);
    return controller;
  }

  /// A Material-chrome host of the editor, at zero deprecations. The
  /// editor is the route content, so a seam `hostDialog`
  /// presentation is pushed on THIS navigator.
  Future<AisetEditorController> pumpMaterialHost(WidgetTester tester,
      {double width = 1280, double height = 900}) async {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = await openRenderController();
    await tester.pumpWidget(MediaQuery(
      data: MediaQueryData.fromView(tester.view),
      child: Localizations(
        locale: const Locale('en'),
        delegates: const <LocalizationsDelegate<dynamic>>[
          DefaultWidgetsLocalizations.delegate,
          ...AppLocalizations.localizationsDelegates,
        ],
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Navigator(
            onGenerateRoute: (_) => PageRouteBuilder<void>(
              pageBuilder: (context, _, _) =>
                  ensureHostBasics(AisetEditor(controller: controller)),
            ),
          ),
        ),
      ),
    ));
    await tester.pump();
    await settle(tester);
    return controller;
  }

  /// The six primary controls' painted widths, in §7's order.
  List<double> sixWidths(WidgetTester tester) => <double>[
        for (final name in ToolbarRow.keys) tester.getSize(keyName(name)).width
      ];

  /// The MEMBERSHIP of the measured group: how many children the command
  /// `Wrap` actually holds.
  ///
  /// WHY THIS IS PART OF THE EQUAL-WIDTH CLAIM AND NOT OF TT-01.
  /// `sixWidths` compares the SIX CONTROLS BY NAME, so it
  /// stays green when a seventh and eighth control JOIN the
  /// measured group — the equality of the original
  /// six is unaffected while the group's shared width
  /// has silently changed for everyone. §7's law is
  /// "the GROUP is sized to its widest label", so the group's size is
  /// part of what TT-02/TT-03 measure. This is also the
  /// assertion that makes §15's placement ruling ("their own row,
  /// NOT the run") enforced by the toolbar suite rather than
  /// only by `editor_ui3_view_commands_test`: a build that
  /// appends the quick squares to `_ToolbarRow.controls`
  /// fails HERE (mutation MUT-V-IN-ROW, which the
  /// by-name width comparison alone provably survived).
  int measuredGroupSize(WidgetTester tester) => tester
      .widget<Wrap>(find.ancestor(
          of: keyName('toolbar-tools'), matching: find.byType(Wrap)))
      .children
      .length;

  /// The painted centre-line of the run [name] sits on.
  double runCentre(WidgetTester tester, String name) =>
      tester.getRect(keyName(name)).center.dy;

  // -- TT-01: the run's membership ------------------------------------------

  group('TT-01 the §7 command run', () {
    testWidgets('holds SIX controls in §7 order and the two retired inline '
        'overflow buttons are gone', (tester) async {
      await pumpEditor(tester, width: 1600, height: 900);

      for (final name in ToolbarRow.keys) {
        expect(keyName(name), findsOneWidget,
            reason: '$name is a control of the command run (§7)');
      }
      // §6/R4: Reload is a PRIMARY button, not a menu entry.
      expect(keyName('toolbar-reload'), findsOneWidget,
          reason: 'Reload kept its own visible button');
      for (final retired in const [
        'toolbar-document',
        'toolbar-operations'
      ]) {
        expect(keyName(retired), findsNothing,
            reason: '$retired is the inline overflow §7 removes');
      }
      expect(
          tester
              .widget<Text>(find.descendant(
                  of: keyName('toolbar-tools'), matching: find.byType(Text))
              .first)
              .data,
          AisetEditorStrings.actionOperations,
          reason: 'the single overflow is labelled by actionOperations');
      expect(
          tester.widget<Semantics>(keyName('toolbar-tools')).properties.label,
          AisetEditorStrings.hintOperations,
          reason: 'the short label is exactly why hintOperations names every '
              'entry (amendment 40)');
      expect(
          tester
              .widget<Text>(find.descendant(
                  of: keyName('details-technical-toggle'),
                  matching: find.byType(Text)))
              .data,
          AisetEditorStrings.detailsTechnicalShow,
          reason: 'the disclosure is a control of the run (§7)');
      expect(tester.takeException(), isNull);
    });

    testWidgets('the dirty indicator stays a separate in-flow line and is NOT '
        'one of the six equal-width controls', (tester) async {
      final controller = await pumpEditor(tester, width: 1600, height: 900);
      expect(keyName('toolbar-dirty'), findsNothing, reason: 'clean document');
      await ToolbarRow.makeDirty(controller);
      await settle(tester);

      expect(keyName('toolbar-dirty'), findsOneWidget,
          reason: 'the badge is state, not a command, so §7 keeps it out of '
              'the measured group');
      // The six are STILL equal with the chip present: the chip must not
      // join the run and re-place it.
      expect(sixWidths(tester).toSet(), hasLength(1),
          reason: 'the dirty chip did not disturb the equal width');
      expect(
          tester.getRect(keyName('toolbar-dirty')).top,
          greaterThan(
              tester.getRect(keyName('toolbar-tools')).bottom - 0.01),
          reason: 'the chip is on its own line under the run');
      expect(tester.takeException(), isNull);
    });
  });

  // -- TT-02/TT-03: equal width ---------------------------------------------

  group('TT-02/TT-03 the six controls share ONE width (§7)', () {
    testWidgets('at a desktop width, and the shared width is WIDER than a '
        'short label needs (so the equality is a floor, not a '
        'coincidence)', (tester) async {
      await pumpEditor(tester, width: 1600, height: 900);
      final widths = sixWidths(tester);
      expect(widths.toSet(), hasLength(1),
          reason: 'all six are exactly one width: $widths');
      // THE GROUP IS SIX, not "six of a larger
      // group": §15's quick squares have their own line, and an
      // equal-width law stated over the wrong group is no law at all.
      expect(measuredGroupSize(tester), 6,
          reason: 'the measured group is EXACTLY §7\'s six controls '
              '(see measuredGroupSize: this is what §15\'s placement '
              'ruling pins in THIS suite)');

      // NON-VACUITY, measured independently of the row's own
      // arithmetic: `Reload` and `Tools…` need far less
      // than the group width, so a missing floor shows up here.
      for (final short in const [
        'toolbar-reload',
        'toolbar-tools',
        'toolbar-validate'
      ]) {
        expect(tester.getSize(keyName(short)).width,
            greaterThan(_naturalButtonWidth(tester, short) + 1.0),
            reason: '$short is stretched past its own label, i.e. the '
                'shared-width floor is really applied');
      }
      // And the group width is the WIDEST label's own
      // box, which is §7's sizing rule.
      final applyNatural = _naturalButtonWidth(tester, 'toolbar-apply');
      expect(widths.first, greaterThanOrEqualTo(applyNatural),
          reason: 'the group is sized to its widest label (Apply changes)');
      expect(widths.first, lessThanOrEqualTo(applyNatural + 1.0),
          reason: 'and never wider than that by more than the one-pixel '
              'rounding allowance');
    });

    testWidgets('at EVERY width and text scalar of the grid, including where '
        'the shared width must be capped by the row itself',
        (tester) async {
      for (final width in const <double>[1600, 840, 500, 360, 300, 180]) {
        for (final scale in const <double>[1.0, 1.5, 2.0, 3.0, 4.0]) {
          final tag = '${width.toInt()} px at $scale×';
          await pumpEditor(tester, width: width, height: 1200, scale: scale);
          final widths = sixWidths(tester);
          expect(widths.toSet(), hasLength(1),
              reason: '§7 equal width holds on $tag: $widths');
          expect(measuredGroupSize(tester), 6,
              reason: 'and the measured group is still §7\'s six on $tag — '
                  'no control may join the run without re-measuring the '
                  'shared width for all (§15 put the quick squares '
                  'OUTSIDE the run)');
          final form = tester.getRect(keyName('aiset-editor-tree'));
          for (final name in ToolbarRow.keys) {
            final r = tester.getRect(keyName(name));
            expect(r.left, greaterThanOrEqualTo(form.left - 0.01),
                reason: '$name starts inside the form on $tag');
            expect(r.right, lessThanOrEqualTo(form.right + 0.01),
                reason: '$name ends inside the form on $tag');
          }
          expect(tester.takeException(), isNull,
              reason: 're-measuring the row must not overflow on $tag');
        }
      }
    });
  });

  // -- TT-04: emphasis by colour only ---------------------------------------

  group('TT-04 emphasis is colour, never size (§7)', () {
    testWidgets('Apply PRIMARY, Discard SECONDARY, the other four '
        'NEUTRAL - at one identical width', (tester) async {
      final controller = await pumpEditor(tester, width: 1600, height: 900);
      await ToolbarRow.makeDirty(controller);
      await settle(tester);
      final theme = AisetTheme.of(tester.element(keyName('toolbar-apply')));

      Border border(String name) =>
          (tester
                      .widget<DecoratedBox>(find.descendant(
                          of: keyName(name), matching: find.byType(DecoratedBox)))
                      .decoration as BoxDecoration)
                  .border! as Border;
      TextStyle label(String name) => tester
          .widget<Text>(
              find.descendant(of: keyName(name), matching: find.byType(Text)))
          .style!;

      expect(border('toolbar-apply').top.color, theme.colors.accent);
      expect(border('toolbar-apply').top.width, 2.0);
      expect(label('toolbar-apply').color, theme.colors.accent);
      expect(label('toolbar-apply').fontWeight, FontWeight.w700);

      expect(border('toolbar-revert').top.color, theme.colors.border);
      expect(border('toolbar-revert').top.width, 1.0);
      expect(label('toolbar-revert').color, theme.colors.secondaryText);

      for (final neutral in const [
        'toolbar-validate',
        'toolbar-reload',
        'details-technical-toggle',
        'toolbar-tools',
      ]) {
        expect(border(neutral).top.color, theme.colors.border,
            reason: '$neutral is a neutral command');
        expect(border(neutral).top.width, 1.0);
        expect(label(neutral).color, theme.colors.fieldText);
        expect(label(neutral).fontWeight, isNull,
            reason: 'a neutral command says nothing about weight');
      }
      // THE §7 CLAIM: none of that emphasis is carried by width.
      expect(sixWidths(tester).toSet(), hasLength(1),
          reason: 'the three levels coexist at one identical width');
      // Non-vacuity: primary and secondary really do differ in colour.
      expect(label('toolbar-revert').color, isNot(label('toolbar-apply').color));
    });
  });

  // -- TT-05/TT-06: the menu and its presentation mode ----------------------

  group('TT-05/TT-06 Tools... opens the §7 menu through the seam', () {
    testWidgets('the menu holds EXACTLY §7\'s five entries then '
        '§15\'s four view commands (nine, in the ruling\'s order) and Reload '
        'is still not one of them', (tester) async {
      // DERIVED FROM §7 + §15 (the anti-circularity rule): the
      // expected nine-row list and its order were
      // written from the ruling before this ran. §7 froze
      // five (Source · Export · Import · Doctor · LKG, Reload deliberately
      // excluded); §15 appends four in its own stated order
      // (Expand all · Collapse all · absent keys · values as
      // text). The count and the order are the contract; the
      // per-command assertions below are the ones ui-r2b shipped for
      // the first five, kept intact.
      await pumpEditor(tester, width: 1280, height: 900);
      ToolsMenu.expectClosed(tester);
      await ToolsMenu.open(tester);
      ToolsMenu.expectOpen(tester);

      // THE COUNT, measured over the seam's POSITIONAL row keys so a
      // tenth row could not hide from a name-addressing assertion.
      final positions = <String>[
        for (var i = 0; i < 12; i++) 'chrome-menu-item:toolbar-tools:$i',
      ];
      expect(
          positions.where((String n) => keyName(n).evaluate().isNotEmpty).length,
          9,
          reason: '§15 grows §7\'s five-entry menu to NINE, and no further');

      // THE ORDER: row i IS allEntryKeys[i].
      for (var i = 0; i < ToolsMenu.allEntryKeys.length; i++) {
        expect(
            find
                .descendant(of: keyName(positions[i]),
                    matching: ToolsMenu.entry(tester, ToolsMenu.allEntryKeys[i]))
                .evaluate()
                .length,
            1,
            reason: 'row $i is `${ToolsMenu.allEntryKeys[i]}` (§7\'s five first, '
                'then §15\'s four in the ruling\'s order)');
      }

      for (final entryKey in ToolsMenu.entryKeys) {
        expect(ToolsMenu.entryLabel(tester, entryKey),
            ToolsMenu.labelOf(entryKey),
            reason: '$entryKey paints its §7 label');
      }
      // §15's four, from the same helper family (their
      // own behaviour is `editor_ui3_view_commands_test`'s; this
      // case owns the MENU'S membership, which is §7 + §15).
      for (final entryKey in ToolsMenu.viewEntryKeys) {
        expect(ToolsMenu.entryLabel(tester, entryKey),
            ToolsMenu.labelOf(entryKey),
            reason: '$entryKey paints its §15 label');
      }
      // §7's order, top to bottom.
      expect(
          tester.getRect(ToolsMenu.entry(tester, 'toolbar-source')).top,
          lessThan(tester
              .getRect(ToolsMenu.entry(tester, 'operations-lkg'))
              .top),
          reason: 'Source is above Last known good (§7 lists them in '
              'that order)');
      expect(
          find
              .descendant(
                  of: ToolsMenu.list(),
                  matching: find.text(AisetEditorStrings.actionReload))
              .evaluate()
              .length,
          0,
          reason: 'Reload is NOT a Tools... entry (R4/§6/§7) — asserted '
              'against the NINE-row list: §15 added view commands, '
              'it did not move Reload back in');
      // THE STRENGTHENED FORM OF THE SAME CLAIM: nine stable
      // keys, none of them a reload key. A text scan alone would pass
      // on a menu that renamed the entry.
      expect(ToolsMenu.allEntryKeys, isNot(contains('toolbar-reload')),
          reason: 'the §15 list carries Reload in neither half');
      for (final name in const [
        'toolbar-reload',
        'operations-reload',
        'view-reload',
      ]) {
        expect(ToolsMenu.entry(tester, name), findsNothing,
            reason: 'no row of the open nine-row menu is addressed by '
                'the retired/rejected key `$name`');
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('inside the editor the menu FLOATS on both real paths: the '
        'theatre for a bare host, the host route under Material chrome',
        (tester) async {
      // Path 2. The editor always installs its own theatre via
      // `ensureHostBasics`, so even a BARE pump gets a real scrim and
      // a real surface box, with ZERO in-flow height.
      await pumpEditor(tester, width: 1280, height: 900);
      expect(AisetChrome.modeOf(tester.element(keyName('toolbar-tools'))),
          AisetChromeMode.overlayFloat,
          reason: 'the editor is never on the inline path: its own '
              'theatre is always reachable');
      await ToolsMenu.open(tester);
      expect(keyName('chrome-scrim:toolbar-tools'), findsOneWidget,
          reason: 'path 2 owns a modal scrim');
      expect(keyName('chrome-panel:toolbar-tools'), findsOneWidget);
      expect(keyName('chrome-mount'), findsOneWidget,
          reason: 'the floating paths mount through a zero-SIZE point, which '
              'is exactly why the chrome cannot be pushed');
      // Measured, not assumed: the mount's HEIGHT is 0, and that is
      // the half the §7 promise depends on. Its WIDTH is
      // the owner's, because `_DraftToolbar`'s
      // `Column` is `CrossAxisAlignment.stretch` and a
      // `SizedBox(width: 0)` under a tight cross-axis
      // constraint reports the constraint, not its own 0.
      // Asserting `Size(0, 0)` here would be a wrong claim about
      // the seam, so the file states the real contract.
      expect(tester.getSize(keyName('chrome-mount')).height, 0.0,
          reason: 'ZERO height: the mount contributes no layout to the '
              'command run');

      // Path 1 under a real Material host.
      await pumpMaterialHost(tester);
      expect(AisetChrome.modeOf(tester.element(keyName('toolbar-tools'))),
          AisetChromeMode.hostDialog,
          reason: 'a Material route stack is what the seam probes for, and '
              'this host provides one');
      await ToolsMenu.open(tester);
      expect(keyName('chrome-menu:toolbar-tools'), findsOneWidget,
          reason: 'path 1 mounts the SAME list on the host route');
      expect(keyName('chrome-scrim:toolbar-tools'), findsNothing,
          reason: 'path 1 uses the ROUTE barrier, which the SDK owns');
      expect(tester.takeException(), isNull);
    });
  });

  // -- TT-07/TT-08/TT-09: the §7 promise, measured --------------------------

  group('TT-07/TT-08/TT-09 the open menu pushes NOTHING down and '
      'dismissing restores the EXACT prior geometry', () {
    Future<void> proveNoPush(WidgetTester tester,
        {required double width, required double height}) async {
      final tag = '${width.toInt()}×${height.toInt()}';
      final controller =
          await pumpEditor(tester, width: width, height: height);
      // A steady state with SOME chrome in flow, so the witness rects
      // are not trivially stable: one staged op (the dirty chip's line)
      // and a typed query (the field bar's clear command).
      await ToolbarRow.makeDirty(controller);
      await settle(tester);
      await tester.enterText(keyName('search-field'), 'volume');
      await settle(tester);

      final before = _chromeRects(tester);
      expect(before.length, greaterThan(6),
          reason: 'precondition: there is chrome to measure ($tag)');

      await ToolsMenu.open(tester);
      expect(keyName('chrome-menu:toolbar-tools'), findsOneWidget,
          reason: 'precondition: the surface is mounted on $tag; a menu that '
              'never opened would pass any layout assertion');
      expect(_chromeRects(tester), before,
          reason: '§7: no chrome rect moves when the menu opens on $tag - '
              'the retired inline overflow buttons did exactly this, which '
              'is the defect this round removes');

      // The surface is genuinely on screen and ANCHORED, so the
      // no-move assertions above are not describing an empty popup.
      final panel = tester.getRect(keyName('chrome-panel:toolbar-tools'));
      expect(panel.width, greaterThan(0));
      expect(panel.height, greaterThan(0));
      final tools = tester.getRect(keyName('toolbar-tools'));
      expect(panel.top, greaterThanOrEqualTo(tools.bottom - 1.0),
          reason: 'the menu hangs UNDER its anchor, not over the run ($tag)');
      // Real containment: the surface stays inside the COVER it
      // floats on - the seam's own theatre box, which the
      // scrim reports exactly - on BOTH axes, so "it moved
      // nothing" is not smuggled in by "it is off-stage".
      //
      // Measured, and named because it is NOT obvious: the
      // cover is the EDITOR's box, not the centered
      // 840-capped form. An anchored menu whose label
      // group is wide can therefore cross the
      // FORM's right edge while staying inside the surface (at
      // 1280 x 1.0x the menu spans 809..1129 against a form of
      // 220..1060). `_AisetChromePlace`
      // clamps the anchor to `box.width - maxWidth`,
      // which is the "nothing past the SCREEN" guarantee §7 asks
      // for; the form-edge crossing is the seam's
      // placement choice and is reported as finding UIR2B-F3.
      final cover = tester.getRect(keyName('chrome-scrim:toolbar-tools'));
      expect(panel.left, greaterThanOrEqualTo(cover.left - 0.01),
          reason: 'the menu is inside the cover horizontally ($tag)');
      expect(panel.right, lessThanOrEqualTo(cover.right + 0.01),
          reason: 'the menu never crosses the right edge of the surface it '
              'floats on ($tag)');
      expect(panel.bottom, lessThanOrEqualTo(cover.bottom + 0.01),
          reason: 'and never past the bottom of the cover ($tag)');

      await ToolsMenu.dismiss(tester);
      ToolsMenu.expectClosed(tester);
      expect(_chromeRects(tester), before,
          reason: 'dismissing restores the prior geometry pixel-for-pixel on '
              '$tag');
      expect(tester.takeException(), isNull, reason: 'on $tag');
    }

    testWidgets('on a PINNED desktop surface (the shape §7 is for)',
        (tester) async {
      await proveNoPush(tester, width: 1280, height: 900);
    });

    testWidgets('on a COMPACT surface where the run wraps to several runs',
        (tester) async {
      await proveNoPush(tester, width: 360, height: 900);
    });

    testWidgets('under a Material host, where the presentation is a ROUTE '
        'covering the editor instead of re-laying it out', (tester) async {
      await pumpMaterialHost(tester);
      final before = _chromeRects(tester);
      await ToolsMenu.open(tester);
      expect(keyName('chrome-menu:toolbar-tools'), findsOneWidget,
          reason: 'precondition: the route-mounted menu is up');
      expect(_chromeRects(tester), before,
          reason: 'a host dialog COVERS the editor rather than re-laying it '
              'out - the §7 promise holds on path 1 too');
      await ToolsMenu.dismiss(tester);
      expect(_chromeRects(tester), before,
          reason: 'and popping the route restores it exactly');
      expect(tester.takeException(), isNull);
    });
  });

  // -- TT-10/TT-11: the compact-width fallback --------------------------

  group('TT-10/TT-11 the run WRAPS with a RIGHT BIAS (§7, user decision '
      '2026-12-09) instead of clipping or collapsing to icons', () {
    testWidgets('at 360 px the six controls occupy more than one run, '
        'the last run hugs the form right edge, and the order survives',
        (tester) async {
      await pumpEditor(tester, width: 360, height: 1200);
      final form = tester.getRect(keyName('aiset-editor-tree'));

      // MORE THAN ONE RUN is the whole point of choosing wrap over
      // icon-collapse; the centres say which controls share a run.
      final centres = <double>{
        for (final name in ToolbarRow.keys) runCentre(tester, name)
      };
      expect(centres.length, greaterThan(1),
          reason: 'the run wrapped at 360 px (one centre line would mean it '
              'did NOT wrap: ${sixWidths(tester)})');

      // RIGHT BIAS: the group's LAST control ends at the form's content
      // right edge (the toolbar applies spacing.edge = 8).
      final tools = tester.getRect(keyName('toolbar-tools'));
      expect(tools.right, closeTo(form.right - 8.0, 0.01),
          reason: 'the wrapped run hugs the RIGHT content edge');

      // And the bottom run is right-aligned AS A GROUP: it does not
      // start at the left edge, and it ends with the overflow.
      final lastCentre = centres.reduce((a, b) => a > b ? a : b);
      final runNames = <String>[
        for (final name in ToolbarRow.keys)
          if ((runCentre(tester, name) - lastCentre).abs() < 1.0) name
      ];
      expect(runNames.last, 'toolbar-tools',
          reason: 'the bottom run ENDS with the overflow, as §7 orders the '
              'group: $runNames');
      final runLefts = <double>[
        for (final name in runNames) tester.getRect(keyName(name)).left
      ];
      expect(runLefts.first, greaterThan(form.left + 8.0),
          reason: 'and it does NOT start at the left edge - a start-aligned '
              'run is the defect §7 rejects');

      // ORDER survives the wrap.
      final ordered = ToolbarRow.keys.toList()
        ..sort((a, b) {
          final ra = tester.getRect(keyName(a));
          final rb = tester.getRect(keyName(b));
          return ra.top != rb.top
              ? ra.top.compareTo(rb.top)
              : ra.left.compareTo(rb.left);
        });
      expect(ordered, ToolbarRow.keys,
          reason: 'wrapping re-flows the run, it does not re-order it');
      expect(tester.takeException(), isNull);
    });

    testWidgets('at 180 px (narrower than the widest label needs) the run '
        'still wraps, one control per run, and NOTHING is past the surface',
        (tester) async {
      await pumpEditor(tester, width: 180, height: 1400);
      final form = tester.getRect(keyName('aiset-editor-tree'));
      final centres = <double>{
        for (final name in ToolbarRow.keys) runCentre(tester, name)
      };
      expect(centres.length, 6,
          reason: 'one control per run at 180 px: ${sixWidths(tester)}');
      for (final name in ToolbarRow.keys) {
        final r = tester.getRect(keyName(name));
        expect(r.right, lessThanOrEqualTo(form.right + 0.01),
            reason: '$name never crosses the right edge');
        expect(r.left, greaterThanOrEqualTo(form.left - 0.01),
            reason: '$name never crosses the left edge');
        expect(r.width, lessThanOrEqualTo(form.width + 0.01),
            reason: 'the capped shared width keeps one control inside the '
                'row');
      }
      expect(sixWidths(tester).toSet(), hasLength(1),
          reason: 'and the six are STILL one width when the cap binds');
      expect(tester.takeException(), isNull,
          reason: 'the wrap is exception-free where a fixed row could '
              'only clip');
    });
  });

  // -- TT-12/TT-13: the entries and their lifetime --------------------------

  group('TT-12/TT-13 the §7 entry keys survive the popup and leave with it', () {
    testWidgets('every entry — §7\'s five AND §15\'s four — is addressed by '
        'its own stable key while the menu is open', (tester) async {
      await pumpEditor(tester, width: 1280, height: 900);
      await ToolsMenu.open(tester);
      // UI-3 STRENGTHENING, NOT A RETARGET: this case existed
      // because the seam keys rows positionally and a §7
      // reorder could otherwise silently repoint a slice
      // suite. §15 adds four rows to the SAME menu, so the hazard the
      // case guards grew, and iterating the nine
      // (`allEntryKeys`) rather than the five is the meaning-preserving
      // direction: each of §7's five is still asserted by name, and
      // §15's four are now covered by the same rule.
      for (final entryKey in ToolsMenu.allEntryKeys) {
        expect(ToolsMenu.entry(tester, entryKey), findsOneWidget,
            reason: '$entryKey addresses the SAME affordance §7/§15 placed '
                'in the menu - the entry keys exist so the '
                'slice suites keep working, and a reorder must not be able '
                'to repoint one');
        expect(
            tester
                .widget<Semantics>(ToolsMenu.entry(tester, entryKey))
                .properties
                .button,
            isTrue,
            reason: '$entryKey announces as a button (amendment 40)');
      }
    });

    testWidgets('after a dismissal the entries are GONE: correct §7 behaviour, '
        'stated on purpose so no suite reads it as a regression',
        (tester) async {
      await pumpEditor(tester, width: 1280, height: 900);
      await ToolsMenu.open(tester);
      ToolsMenu.expectOpen(tester);
      await ToolsMenu.dismiss(tester);
      ToolsMenu.expectClosed(tester);
      // The controls the run OWNS stay; only the menu content is
      // torn down.
      expect(keyName('toolbar-reload'), findsOneWidget);
      expect(keyName('details-technical-toggle'), findsOneWidget);
      expect(keyName('toolbar-tools'), findsOneWidget,
          reason: 'the overflow button stays (it is a primary control); its '
              'CONTENT does not');
    });

    testWidgets('tapping an entry CLOSES the menu and opens its panel '
        '(§D0 carried into §7)', (tester) async {
      await pumpEditor(tester, width: 1280, height: 900);
      await ToolsMenu.openAndTap(tester, 'operations-doctor');
      expect(keyName('chrome-menu:toolbar-tools'), findsNothing,
          reason: 'an enabled entry closes the menu it came from (§D0)');
      expect(keyName('doctor-panel'), findsOneWidget,
          reason: 'and opens its own panel - the command is live, not '
              'decorative');
      expect(tester.takeException(), isNull);
    });

    testWidgets('the open menu is MODAL: a tap aimed at a primary '
        'control is taken by the scrim, which closes the menu and fires NO '
        'command (the §D0 reload/reset hooks are therefore defensive, not '
        'the user path)', (tester) async {
      final controller = await pumpEditor(tester, width: 1280, height: 900);
      await ToolsMenu.open(tester);
      ToolsMenu.expectOpen(tester);
      final stagedBefore = controller.stagedOperations.length;

      // The tap lands on the scrim, NOT on `Reload`.
      await tester.tap(keyName('toolbar-reload'), warnIfMissed: false);
      await settle(tester);
      expect(keyName('chrome-menu:toolbar-tools'), findsNothing,
          reason: 'the scrim took the outside tap and the seam dismissed the '
              'menu through onClose');
      expect(controller.stagedOperations.length, stagedBefore,
          reason: 'and no command ran: a modal popup does not '
              'also press the button under it');
      expect(keyName('toolbar-status'), findsNothing,
          reason: 'the honest absence of a Reload answer is the proof the '
              'tap was absorbed rather than delivered');
      expect(tester.takeException(), isNull);
    });

    testWidgets('the menu NEVER survives a controller swap: a new '
        'document closes it with every other piece of per-document view '
        'state (§D0 lifecycle)', (tester) async {
      await pumpEditor(tester, width: 1280, height: 900);
      await ToolsMenu.open(tester);
      ToolsMenu.expectOpen(tester);

      // The shipped swap idiom: a DIFFERENT controller on
      // the same widget slot.
      final other = await openRenderController();
      tester.view.physicalSize = const Size(1280, 900);
      await tester.pumpWidget(MediaQuery(
        data: MediaQueryData.fromView(tester.view),
        child: AisetEditor(controller: other),
      ));
      await settle(tester);
      expect(keyName('chrome-menu:toolbar-tools'), findsNothing,
          reason: 'an open menu is per-document presentation state and a '
              'swap is a different document');
      expect(tester.takeException(), isNull,
          reason: 'and the seam tore its surface down cleanly with the '
              'owner');
    });
  });

  // -- TT-14: Details as a control of the run -------------------------------

  group('TT-14 Details is a command-run control with its shipped keys', () {
    testWidgets('its label flips Details / Hide details, its contract line '
        'travels with it, and it still opens and closes the tree key/type '
        'lines', (tester) async {
      await pumpEditor(tester, width: 1280, height: 900);
      String rowLabel() => tester
          .widget<Text>(find.descendant(
              of: keyName('details-technical-toggle-label'),
              matching: find.byType(Text)))
          .data!;

      expect(rowLabel(), AisetEditorStrings.detailsTechnicalShow,
          reason: 'the collapsed label is the ARB resource §7 renamed');
      expect(
          tester.widget<Semantics>(keyName('details-technical-toggle'))
              .properties
              .label,
          AisetEditorStrings.hintTechnicalDetails,
          reason: 'the amendment-40 hint rides the control and does not '
              'change with the state');
      expect(keyName('details-technical-hint'), findsOneWidget,
          reason: 'the visible contract sentence moved WITH the control');
      expect(tester.widget<Text>(keyName('details-technical-hint')).data,
          AisetEditorStrings.hintTechnicalDetails,
          reason: 'ONE ARB resource for the semantics hint and the painted '
              'line, as the retired widget guaranteed');
      expect(
          tester.getRect(keyName('details-technical-hint')).top,
          greaterThan(
              tester.getRect(keyName('details-technical-toggle')).bottom -
                  0.01),
          reason: 'the line is under the run it explains');

      await tester.tap(keyName('details-technical-toggle'),
          warnIfMissed: false);
      await settle(tester);
      expect(rowLabel(), AisetEditorStrings.detailsTechnicalHide,
          reason: 'the label names what the NEXT tap does');
      expect(keyName('row-key:/ui/volume'), findsOneWidget,
          reason: 'the disclosure still reveals the stored key');
      expect(keyName('row-type:/ui/volume'), findsOneWidget,
          reason: 'and the type');

      await tester.tap(keyName('details-technical-toggle'),
          warnIfMissed: false);
      await settle(tester);
      expect(rowLabel(), AisetEditorStrings.detailsTechnicalShow);
      expect(keyName('row-key:/ui/volume'), findsNothing,
          reason: 'and it hides them again: the toggle is symmetric in '
              'its new home');
      expect(keyName('details-technical-toggle'), findsOneWidget,
          reason: 'EXACTLY ONCE, in the run - no leftover tree row');
      expect(tester.takeException(), isNull);
    });

    testWidgets('it is a keyboard tab stop like every other control of the '
        'run, and ENTER fires it (SPEC §20)', (tester) async {
      await pumpEditor(tester, width: 1280, height: 900);
      final node = Focus.of(tester.element(keyName('details-technical-toggle')));
      expect(node.canRequestFocus, isTrue,
          reason: '§7 moved the control onto _ToolbarButton, which owns a '
              'Focus node exactly as _TapArea did');
      expect(node.skipTraversal, isFalse,
          reason: 'and it is a member of the default traversal, so Tab '
              'reaches it in the command run');
      node.requestFocus();
      await settle(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
      await settle(tester);
      expect(keyName('row-key:/ui/volume'), findsOneWidget,
          reason: 'ENTER on the focused disclosure opens it from the command '
              'run');
    });
  });
}

// -- helpers -----------------------------------------------------------------

Finder keyName(String name) =>
    find.byKey(ValueKey<String>(name), skipOffstage: false);

/// The painted rects of the chrome §7 must not move: the run's own
/// controls, its disclosure caption, the capped band, the search field
/// bar and the tree viewport.
Map<String, Rect> _chromeRects(WidgetTester tester) {
  final names = <String>[
    ...ToolbarRow.keys,
    'details-technical-hint',
    'aiset-editor-chrome',
    'search-panel',
    'aiset-editor-scroll',
  ];
  return <String, Rect>{
    for (final name in names)
      if (keyName(name).evaluate().isNotEmpty) name: tester.getRect(keyName(name))
  };
}

/// The width `_ToolbarButton` would take at its NATURAL size: the label's
/// own single-line intrinsic width plus the button's horizontal padding
/// and its 1 px border on each side.
///
/// This is deliberately an INDEPENDENT re-measurement (it does not
/// read `_ToolbarRowExtent`) so the equal-width assertions cannot be
/// satisfied by the same arithmetic they are testing.
double _naturalButtonWidth(WidgetTester tester, String keyName_) {
  final element = tester.element(keyName(keyName_));
  final text = tester
      .widget<Text>(
          find.descendant(of: keyName(keyName_), matching: find.byType(Text)))
      .data!;
  final style = tester
      .widget<Text>(
          find.descendant(of: keyName(keyName_), matching: find.byType(Text)))
      .style!;
  final paint = AisetPaint.of(element);
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: Directionality.of(element),
    textScaler: MediaQuery.textScalerOf(element),
    maxLines: 1,
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width.ceilToDouble() + 2 * paint.spacing.buttonGap + 2;
}
