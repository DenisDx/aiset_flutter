import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';

import 'test_utils/l10n_goldens.dart';
import 'test_utils/render_fixtures.dart';

// `proposal_1.md` VISUAL row 2, the "technical details" half:
//
//   "keep technical keys/types available in details without hiding
//    security, read-only or error states"
//
// and its acceptance sentence, proved here for BOTH widths:
//
//   "At 360 and 1280 logical pixels, the same setting must remain
//    findable by label AND key, keyboard-editable, and visible after
//    search/reveal."
//
// The shipped shape this file pins:
//
//  * ONE global disclosure at the TOP of the tree body, key
//    `details-technical-toggle`, real text chrome whose label flips
//    (`detailsTechnicalShow` ⇄ `detailsTechnicalHide`), default
//    CLOSED. Its amendment-40 hint goes to semantics AND is
//    painted as the visible line `details-technical-hint`.
//  * Collapsed, a row paints title + value + its indicator
//    chips; `row-key:<pointer>` and `row-type:<pointer>` are
//    ABSENT — they are the technical text the disclosure owns.
//  * Expanded, the same two widgets (and the same keys) appear: the
//    key as the name column's second line, the type as the
//    indicator group's first label. Conditional RENDER only — nothing
//    was renamed, moved to a dialog, or made reachable one way only.
//  * The SECURITY/STATE indicators are NEVER part of the
//    disclosure: `chip-secret`, `chip-readonly`, `chip-required`,
//    `chip-const`, `chip-pending`, `chip-invalid` and
//    `chip-noteditable` are asserted present COLLAPSED, which is the
//    half of row 2 that a "hide the technical stuff"
//    implementation gets wrong.
//  * The descriptor's help line (`row-description:`) is not technical
//    data either and stays visible collapsed.
//  * SEARCH BY KEY does not depend on the painted key text: the
//    controller's search walks the authorized MODEL, so a
//    collapsed tree still answers a key query and still
//    reveals/scrolls to the row. That is asserted here rather
//    than assumed.
//  * Toggling resets NEITHER the staged draft NOR the focus — the
//    `editor_ui4a_import_review_order_test.dart` V3 pattern
//    (real focus + a half-typed buffer + a staged operation, checked
//    across the toggle), applied to the tree's own disclosure.
//
// Geometry is read from PAINTED rects of the real keyed parts
// (the `ui01_breakpoint_test.dart` pattern); chrome text is asserted
// against the `AisetEditorStrings` goldens, never retyped.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // -- helpers ---------------------------------------------------------------

  /// Tall enough that nothing is offstage unless a test
  /// deliberately picks a SHORT [height].
  Future<AisetEditorController> pumpEditor(
    WidgetTester tester, {
    required double width,
    double height = 8000,
    AisetMemoryStorage? store,
    Principal? principal,
  }) async {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller =
        await openRenderController(store: store, principal: principal);
    await tester.pumpWidget(AisetEditor(controller: controller));
    await tester.pump();
    return controller;
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
    }
  }

  /// Drains the reveal highlight's timer so no test ends with a live
  /// timer (the `editor_search_status_test.dart` convention).
  Future<void> settleHighlight(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 2));
    await settle(tester);
  }

  Finder key(String keyName) =>
      find.byKey(ValueKey<String>(keyName), skipOffstage: false);

  /// The `Semantics` node of the disclosure.
  ///
  /// ui-r2b (`proposal_ui_update1.md` §7): the disclosure moved from the
  /// tree body (where `_TapArea` carried the key on a `KeyedSubtree`
  /// INSIDE its `Semantics`, so the node was an ANCESTOR) into the
  /// toolbar's `_ToolbarButton`, which carries the stable key
  /// ON the `Semantics` node itself. Same control, same
  /// announcement, one level closer to the widget that makes it.
  Semantics toggleSemantics(WidgetTester tester) =>
      tester.widget<Semantics>(key('details-technical-toggle'));

  /// Taps the disclosure and asserts the OBSERVABLE
  /// consequence, so a test never measures a state it only
  /// THINKS it set.
  Future<void> toggleDetails(WidgetTester tester,
      {required bool expectOpen}) async {
    await tester.tap(key('details-technical-toggle'), warnIfMissed: false);
    await tester.pump();
    expect(key('row-key:/ui/volume'),
        expectOpen ? findsOneWidget : findsNothing,
        reason: 'precondition: the disclosure is now '
            '${expectOpen ? "OPEN" : "CLOSED"}');
  }

  Future<void> typeQuery(WidgetTester tester, String query) async {
    await tester.tap(key('search-field'));
    await tester.pump();
    await tester.enterText(key('search-field'), query);
    await settle(tester);
  }

  // -- 1. the disclosure line itself ------------------------------

  group('the technical-details disclosure control', () {
    testWidgets('one labelled toggle sits at the TOP of the tree body, before '
        'the first section header line and before the first row',
        (tester) async {
      await pumpEditor(tester, width: 1600);

      expect(key('details-technical-toggle'), findsOneWidget,
          reason: 'exactly ONE global disclosure, not one per row');
      final toggle = tester.getRect(key('details-technical-toggle'));
      // `proposal_ui_update1.md` §5: the first section's header IS its
      // own row title (the separate heading widget is
      // retired), so the disclosure must still precede that line — the
      // shipped RELATIVE slot of the pinned chrome.
      final heading = tester.getRect(key('row-title:/ui'));
      final rowClosed = tester.getRect(key('node-row:/ui'));
      final apiClosed = tester.getRect(key('row-title:/api'));
      final firstRow = tester.getRect(key('node-row:'));
      expect(toggle.top, lessThan(heading.top),
          reason: 'the reader decides about technical data BEFORE reading '
              'any section');
      expect(toggle.top, lessThan(firstRow.top));
      // Non-vacuity: the header line really is a later row of the
      // live list, so the measurement above is not reading the
      // toggle's own label or a zero-height box.
      expect(heading.top, greaterThan(firstRow.top),
          reason: '/ui is a row below the root row');
      expect(heading.height, greaterThan(0));

      // THE §5 DISCLOSURE HALF: §5 moved the
      // header onto the container's OWN row, so the disclosure's
      // effect on a section is now measurable ON the header
      // row: opening the details adds the stored KEY line UNDER
      // the header, so the header row grows
      // DOWNWARDS while the header LINE itself does not
      // move, and a later section's header is pushed down with the
      // live list. Under the retired heading widget this measurement
      // read a second line above the row. (The header row's
      // horizontal edges are guarded by `ui-2` UI2-B and
      // `editor_row_alignment_test` ALIGN-03, which go RED on a
      // header-only padding change.)
      await tester.tap(key('details-technical-toggle'), warnIfMissed: false);
      await tester.pump();
      expect(key('row-key:/ui'), findsOneWidget,
          reason: 'precondition: the disclosure is open and the header '
              'row paints its stored key');
      final headingOpen = tester.getRect(key('row-title:/ui'));
      final rowOpen = tester.getRect(key('node-row:/ui'));
      final apiOpen = tester.getRect(key('row-title:/api'));

      expect(headingOpen.top, closeTo(heading.top, 0.01),
          reason: 'the header line does not move: the key is the line BELOW '
              'it, never a second header above it');
      expect(tester.getRect(key('row-key:/ui')).top,
          greaterThan(headingOpen.bottom - 0.01),
          reason: 'the technical key really is under the header line');
      expect(rowOpen.bottom, greaterThan(rowClosed.bottom),
          reason: 'the header row grows by the key line it gained '
              '(${rowClosed.height} -> ${rowOpen.height})');
      expect(apiOpen.top, greaterThan(apiClosed.top),
          reason: 'and a later section\'s header moves DOWN with the live '
              'list — proof the headers are rows of the tree, not a fixed '
              'overlay line');
      expect(tester.getRect(key('details-technical-toggle')).top,
          lessThan(headingOpen.top),
          reason: 'the ordering survives the disclosure: the toggle is still '
              'above the first section header line');
    });

    testWidgets('the control is real TEXT that flips its own wording and '
        'publishes its hint to semantics (amendment 40, no icon-only '
        'control)', (tester) async {
      await pumpEditor(tester, width: 1280);

      String label() => tester
          .widget<Text>(find.descendant(
              of: key('details-technical-toggle-label'),
              matching: find.byType(Text)))
          .data!;

      expect(label(), AisetEditorStrings.detailsTechnicalShow);
      expect(toggleSemantics(tester).properties.button, isTrue);
      expect(toggleSemantics(tester).properties.label,
          AisetEditorStrings.hintTechnicalDetails,
          reason: 'the amendment-40 hint rides the control\'s own semantics '
              'node, the _FlatButton/_TapArea shape');

      await toggleDetails(tester, expectOpen: true);
      expect(label(), AisetEditorStrings.detailsTechnicalHide,
          reason: 'the label names what the NEXT tap does');
      expect(toggleSemantics(tester).properties.label,
          AisetEditorStrings.hintTechnicalDetails,
          reason: 'the hint is the contract and does not change with the '
              'state');
    });

    testWidgets('the same hint sentence is VISIBLE under the control, from the '
        'one ARB resource (a reader must know the contract before opening it)',
        (tester) async {
      await pumpEditor(tester, width: 1280);
      final visible = tester
          .widget<Text>(key('details-technical-hint'))
          .data!;
      expect(visible, AisetEditorStrings.hintTechnicalDetails,
          reason: 'the painted line and the semantics hint are the SAME string, '
              'not a second copy');
      expect(visible, contains('Security'),
          reason: 'the sentence itself states that security/read-only '
              'states are never hidden');
      // The wording is chrome text, so the golden equality
      // above is the whole anti-hardcoding claim.
      expect(find.text(AisetEditorStrings.detailsTechnicalShow), findsOneWidget);
    });

    testWidgets('the disclosure is keyboard-activatable like every other control',
        (tester) async {
      await pumpEditor(tester, width: 1280);
      final toggle = tester.element(key('details-technical-toggle'));
      final focus = Focus.of(toggle);
      expect(focus.canRequestFocus, isTrue,
          reason: 'the tap-only control of row 1a\'s era is not acceptable for '
              'the disclosure either');
      focus.requestFocus();
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(key('row-key:/ui/volume'), findsOneWidget,
          reason: 'ENTER on the focused disclosure opens it');
    });
  });

  // -- 2. what the disclosure hides and shows -----------------------------

  group('collapsed vs expanded', () {
    testWidgets('COLLAPSED (the shipped default): the row paints title + '
        'value, and the technical key/type text is absent',
        (tester) async {
      await pumpEditor(tester, width: 1280);

      expect(key('row-title:/ui/volume'), findsOneWidget);
      expect(key('row-value:/ui/volume'), findsOneWidget);
      expect(key('row-key:/ui/volume'), findsNothing,
          reason: 'row 2: "repeated keys such as `Volume volume` compete with the '
              'human label" — collapsed, the key is not painted');
      expect(key('row-type:/ui/volume'), findsNothing);
      expect(key('row-key:/ui/voice'), findsNothing);
      expect(key('row-type:/ui/voice'), findsNothing);
    });

    testWidgets('COLLAPSED does NOT hide a security, read-only, required, const, '
        'pending or invalid state (the explicit half of row 2)',
        (tester) async {
      // A staged operation + an invalid-on-disk document, so the
      // PENDING and INVALID indicators are actually on screen in the
      // collapsed state this test is about.
      final store = AisetMemoryStorage(
          initialText: kSixLeafDocument.replaceFirst('must: 1,', ''));
      final service = AisetService();
      service.register(AisetDocumentRegistration(
        documentId: 'cfg',
        storage: store,
        descriptorSource: kRenderDescriptor,
      ));
      final controller = AisetEditorController(
        service: service,
        documentId: 'cfg',
        principal: Principal.demo(),
        snapshot: await service.load('cfg', principal: Principal.demo()),
      );
      tester.view.physicalSize = const Size(1280, 8000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(AisetEditor(controller: controller));
      await tester.pump();
      controller.showAbsent = true; // the /must row is the absent one
      await tester.pump();

      // Preconditions, so the group cannot pass vacuously.
      expect(controller.snapshot!.invalidOnDisk, isTrue,
          reason: 'fixture: the stored document is invalid on disk');
      await controller.stageOperation(const AisetOperation(
          kind: AisetOperationKind.set, path: '/ui/volume', valueText: '7'));
      await tester.pump();
      expect(key('row-key:/ui/volume'), findsNothing,
          reason: 'and the disclosure is still CLOSED while we read them');

      const alwaysVisible = [
        'chip-secret:/api/token', // security
        'chip-readonly:/locked', // read-only
        'chip-required:/must', // required
        'chip-const:/pinned', // const
        'chip-pending:/ui/volume', // a staged draft
        'chip-invalid:/must', // an error state
      ];
      for (final id in alwaysVisible) {
        expect(key(id), findsOneWidget,
            reason: '$id must render COLLAPSED — collapsing the details may '
                'hide a key or a type, never a security/read-only/error '
                'state');
      }
      // The help line is not technical data either.
      expect(key('row-description:/ui/voice'), findsOneWidget,
          reason: 'the descriptor description stays visible collapsed');

      // Expanding keeps every one of them (a state never DISAPPEARS
      // because the reader asked for more text).
      await toggleDetails(tester, expectOpen: true);
      for (final id in alwaysVisible) {
        expect(key(id), findsOneWidget, reason: '$id survives the expand too');
      }
      expect(key('row-description:/ui/voice'), findsOneWidget);
    });

    testWidgets('EXPANDED shows the key and the type again, and the two '
        'states differ by EXACTLY those two parts', (tester) async {
      await pumpEditor(tester, width: 1280);
      final collapsedKeys = renderedKeyNames(tester);

      await toggleDetails(tester, expectOpen: true);
      expect(key('row-key:/ui/volume'), findsOneWidget);
      expect(key('row-type:/ui/volume'), findsOneWidget);
      expect(key('row-key:/ui/voice'), findsOneWidget);
      expect(key('row-type:/ui/voice'), findsOneWidget);
      final expandedKeys = renderedKeyNames(tester);

      // A row whose title IS its key has no key line in
      // EITHER state (nothing to duplicate) — the condition is the
      // pre-existing one, unchanged.
      expect(key('row-key:/profiles/p1'), findsNothing,
          reason: 'profiles/p1 is untitled: title == key, so no duplicate key '
              'line, expanded or not');

      // The set difference is exactly the technical vocabulary:
      // every added key is a `row-key:` or a `row-type:`, and NOTHING is
      // removed. So the disclosure cannot hide a state, and
      // cannot reveal an affordance either.
      final added = expandedKeys.difference(collapsedKeys);
      final removed = collapsedKeys.difference(expandedKeys);
      expect(removed, isEmpty,
          reason: 'expanding must only ADD text: $removed');
      final notTechnical = added
          .where((k) =>
              !k.startsWith('row-key:') && !k.startsWith('row-type:'))
          .toList();
      expect(notTechnical, isEmpty,
          reason: 'the only parts the disclosure reveals are the stored '
              'key and the type: $notTechnical');
      expect(added.where((k) => k.startsWith('row-key:')), isNotEmpty);
      expect(added.where((k) => k.startsWith('row-type:')), isNotEmpty);
    });

    testWidgets('a repeat tap HIDES the technical text again (the toggle is '
        'symmetric, not one-way)', (tester) async {
      await pumpEditor(tester, width: 1280);
      await toggleDetails(tester, expectOpen: true);
      await toggleDetails(tester, expectOpen: false);
      expect(key('row-key:/ui/volume'), findsNothing);
      expect(key('row-type:/ui/volume'), findsNothing);
      expect(key('row-value:/ui/volume'), findsOneWidget,
          reason: 'hiding the details leaves the VALUE alone');
    });
  });

  // -- 3. findable by label AND key, visible after search/reveal ------------------

  for (final (width, label) in const [(360.0, '360'), (1280.0, '1280')]) {
    group('row 2 acceptance at ${label}px (details COLLAPSED)', () {
      testWidgets('a setting is findable by LABEL', (tester) async {
        final controller = await pumpEditor(tester, width: width);
        await typeQuery(tester, 'Volume');
        final hits = controller.search('Volume').hits;
        expect(hits.map((h) => h.path), contains('/ui/volume'));
        expect(key('search-row-tap:/ui/volume'), findsOneWidget,
            reason: 'the label query the reader can actually see paints '
                'its result row');
        expect(key('search-match-title:/ui/volume'), findsOneWidget);
      });

      testWidgets('the SAME setting is findable by KEY while the key text is '
          'NOT painted — search walks the model, not the screen',
          (tester) async {
        final controller = await pumpEditor(tester, width: width);
        expect(key('row-key:/ui/volume'), findsNothing,
            reason: 'precondition: the key is hidden at this width/state');

        await typeQuery(tester, 'volume');
        expect(key('search-row-tap:/ui/volume'), findsOneWidget,
            reason: 'the pointer token is searchable even collapsed');
        expect(key('search-match-key:/ui/volume'), findsOneWidget);
        expect(controller.search('volume').hits.map((h) => h.path),
            contains('/ui/volume'));
      });

      testWidgets('REVEAL from a key hit scrolls the row into the viewport and '
          'the row is readable when it lands (row 2: "visible after '
          'search/reveal")', (tester) async {
        // A DELIBERATELY SHORT surface: the target row starts BELOW
        // the fold, so "visible after reveal" is a claim about
        // scrolling and not a trivially-true one.
        const double surfaceHeight = 320;
        final controller =
            await pumpEditor(tester, width: width, height: surfaceHeight);
        // The target is the tree's LAST row, which is below the
        // fold at BOTH swept widths on a 320px-tall surface.
        // (Measured: `/profiles/p1` is at y=800 at 360px and
        // y=617 at 1280px, while the viewport ends at 320.)
        await typeQuery(tester, 'p1');
        final row = key('node-row:/profiles/p1');

        // Precondition: the row is off-screen BELOW the viewport,
        // otherwise the assertions below prove nothing.
        final beforeReveal = tester.getRect(row);
        expect(beforeReveal.top, greaterThanOrEqualTo(surfaceHeight),
            reason: 'fixture: /profiles/p1 starts below the ${label}px fold '
                '($beforeReveal)');

        await tester.tap(key('search-row-tap:/profiles/p1'),
            warnIfMissed: false);
        await settle(tester);
        await settleHighlight(tester);

        final afterReveal = tester.getRect(row);
        expect(afterReveal.top, greaterThanOrEqualTo(0),
            reason: 'the revealed row is inside the viewport');
        expect(afterReveal.bottom, lessThanOrEqualTo(surfaceHeight),
            reason: 'the WHOLE row, not just its top edge, is on screen at '
                '${label}px');
        expect(afterReveal.top, lessThan(beforeReveal.top),
            reason: 'anti-vacuity: the viewport really moved');
        expect(key('reveal-message'), findsNothing,
            reason: 'a found reveal says nothing — the row IS the answer');
        expect(key('row-title:/profiles/p1'), findsOneWidget);
        expect(key('row-value:/profiles/p1'), findsOneWidget);
        expect(controller.snapshot, isNotNull);
      });

      testWidgets('reveal from ABOVE the fold scrolls back UP: the '
          'row revealed while the reader was scrolled to the '
          'document\'s end is brought back into view',
          (tester) async {
        const double surfaceHeight = 320;
        await pumpEditor(tester, width: width, height: surfaceHeight);
        // Scroll to the BOTTOM of the form first, so the
        // target ends up ABOVE the viewport.
        await tester.drag(key('aiset-editor-scroll'), const Offset(0, -4000));
        await settle(tester);
        final deepRow = tester.getRect(key('node-row:/profiles/p1'));
        expect(deepRow.top, lessThanOrEqualTo(surfaceHeight),
            reason: 'precondition: the tree\'s last row is on screen');
        expect(key('node-row:/ui/volume'), findsOneWidget,
            reason: 'the target row exists but is above the viewport');
        expect(tester.getRect(key('node-row:/ui/volume')).bottom,
            lessThanOrEqualTo(0),
            reason: 'the target is entirely ABOVE the fold');

        await typeQuery(tester, 'volume');
        await tester.tap(key('search-row-tap:/ui/volume'),
            warnIfMissed: false);
        await settle(tester);
        await settleHighlight(tester);

        final row = tester.getRect(key('node-row:/ui/volume'));
        expect(row.top, greaterThanOrEqualTo(0));
        expect(row.bottom, lessThanOrEqualTo(surfaceHeight),
            reason: 'a reveal above the fold scrolls back up to it');
      });

      testWidgets('reveal still works with the details OPEN, and the '
          'revealed row shows its technical parts in view too', (tester) async {
        const double surfaceHeight = 320;
        await pumpEditor(tester, width: width, height: surfaceHeight);
        await toggleDetails(tester, expectOpen: true);
        await typeQuery(tester, 'volume');
        await tester.tap(key('search-row-tap:/ui/volume'),
            warnIfMissed: false);
        await settle(tester);
        await settleHighlight(tester);

        final row = tester.getRect(key('node-row:/ui/volume'));
        expect(row.top, greaterThanOrEqualTo(0));
        expect(row.bottom, lessThanOrEqualTo(surfaceHeight));
        expect(key('row-key:/ui/volume'), findsOneWidget);
        expect(key('row-type:/ui/volume'), findsOneWidget);
      });

      testWidgets('reveal into a COLLAPSED section expands and scrolls the row '
          'into view at ${label}px (the ancestor-expansion half plus the '
          'scroll half)', (tester) async {
        const double surfaceHeight = 320;
        await pumpEditor(tester, width: width, height: surfaceHeight);
        // Fold /ui away first, so the reveal has real work to do.
        //
        // ui-r2b (§7) made this fold need a scroll: the
        // disclosure control joined the toolbar's command run, so on
        // this short surface the run plus its caption line occupy
        // most of the viewport and the `/ui` row sits below the
        // fold. A tap aimed at an off-screen toggle is silently
        // absorbed by whatever is on screen and the section
        // never folds, which is exactly the precondition
        // failure this case must not paper over. So the row is
        // brought on stage first and the tap is then a
        // real pointer press on the real control.
        await tester.ensureVisible(key('row-toggle:/ui'));
        await tester.pump();
        await tester.tap(key('row-toggle:/ui'), warnIfMissed: false);
        await tester.pump();
        expect(key('node-row:/ui/volume'), findsNothing,
            reason: 'precondition: the target row is not in the tree at all');

        await typeQuery(tester, 'volume');
        await tester.tap(key('search-row-tap:/ui/volume'), warnIfMissed: false);
        await settle(tester);
        await settleHighlight(tester);

        expect(key('node-row:/ui/volume'), findsOneWidget,
            reason: 'the ancestor chain opened');
        final row = tester.getRect(key('node-row:/ui/volume'));
        expect(row.top, greaterThanOrEqualTo(0),
            reason: 'and the row is scrolled on screen');
        expect(row.bottom, lessThanOrEqualTo(surfaceHeight));
      });
    });
  }

  // -- 4. toggling resets neither the draft nor the focus ----------------------

  testWidgets('opening and closing the technical details resets NEITHER the '
      'staged draft NOR a field\'s REAL FOCUS and buffer (proposal_1.md 119-121)',
      (tester) async {
    final controller = await pumpEditor(tester, width: 1280);
    await controller.stageOperation(const AisetOperation(
        kind: AisetOperationKind.set, path: '/ui/volume', valueText: '7'));
    await settle(tester);
    final draftBefore = controller.pendingOperations.length;
    final epochBefore = controller.draftEpoch;
    expect(draftBefore, 1, reason: 'fixture: one operation is staged');

    // A real focus with a half-typed buffer, somewhere the
    // disclosure's rebuild could plausibly break it.
    await tester.tap(key('search-field'));
    await tester.pump();
    await tester.enterText(key('search-field'), 'vol');
    await settle(tester);
    final search = tester.widget<EditableText>(key('search-field'));
    expect(search.focusNode.hasFocus, isTrue,
        reason: 'precondition: the search field holds real focus');
    final bufferBefore = search.controller;
    expect(bufferBefore.text, 'vol');

    await toggleDetails(tester, expectOpen: true);
    expect(controller.pendingOperations.length, draftBefore,
        reason: 'the disclosure writes nothing');
    expect(controller.draftEpoch, epochBefore,
        reason: 'not even a draft-epoch bump: the batch is untouched');
    expect(search.focusNode.hasFocus, isTrue,
        reason: 'the focus survived the rebuild');
    expect(tester.widget<EditableText>(key('search-field')).controller,
        same(bufferBefore),
        reason: 'literally the same EditableTextState, so the search field was '
            'not rebuilt into a new slot');
    expect(bufferBefore.text, 'vol', reason: 'the buffer survived');
    // And the row the disclosure just changed is the SAME element:
    // a key change here would destroy an open inline editor.
    expect(key('row-key:/ui/volume'), findsOneWidget);

    await toggleDetails(tester, expectOpen: false);
    expect(controller.pendingOperations.length, draftBefore);
    expect(controller.draftEpoch, epochBefore);
    expect(search.focusNode.hasFocus, isTrue);
    expect(bufferBefore.text, 'vol');
  });

  testWidgets('a row\'s OPEN inline editor survives the disclosure toggle '
      '(amendment 17 input preservation, applied to this rebuild)',
      (tester) async {
    final controller = await pumpEditor(tester, width: 1280);
    await tester.tap(key('row-value:/ui/volume'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(key('editor-field:/ui/volume'), findsOneWidget);
    await tester.enterText(key('editor-field:/ui/volume'), '9');
    await tester.pump();
    final field = tester.widget<EditableText>(key('editor-field:/ui/volume'));
    expect(field.focusNode.hasFocus, isTrue);

    await toggleDetails(tester, expectOpen: true);
    expect(key('editor-field:/ui/volume'), findsOneWidget,
        reason: 'the editor stayed open across the disclosure');
    final after = tester.widget<EditableText>(key('editor-field:/ui/volume'));
    expect(after.controller.text, '9', reason: 'its buffer survived');
    expect(identical(after.controller, field.controller), isTrue,
        reason: 'the same state object: the row was not remounted');
    expect(controller.pendingOperations, isEmpty,
        reason: 'and nothing staged itself on the way');
  });

  // -- 5. the key/type text is REAL text, not an icon ---------------

  testWidgets('expanded, the key line and the type label are painted TEXT a '
      'reader can select and a test can read (row 2 gives no icon-only '
      'technical chrome)', (tester) async {
    await pumpEditor(tester, width: 1280);
    await toggleDetails(tester, expectOpen: true);

    expect(tester.widget<Text>(key('row-key:/ui/volume')).data,
        'volume',
        reason: 'the STORED key token, verbatim — the pointer, not a glyph');
    // The type key sits on the indicator's Semantics
    // container; the painted text is its descendant.
    expect(
        tester
            .widget<Text>(find.descendant(
                of: key('row-type:/ui/volume'), matching: find.byType(Text)))
            .data,
        AisetEditorStrings.typeInt);
    expect(
        tester
            .widget<Semantics>(key('row-type:/ui/volume'))
            .properties
            .button,
        isNot(true),
        reason: 'the type label is a quiet indicator, not a button, '
            'exactly as before the disclosure existed');
  });
}

/// Every `ValueKey<String>` name painted in the tree — the surface
/// the collapsed/expanded set difference is computed from.
///
/// Reading the whole key SET (instead of naming the
/// expected absences one by one) is what makes the
/// "the disclosure reveals nothing else" claim exact.
Set<String> renderedKeyNames(WidgetTester tester) {
  final names = <String>{};
  for (final element in find
      .byWidgetPredicate((w) => w.key is ValueKey<String>)
      .evaluate()) {
    final value = (element.widget.key as ValueKey<String>).value;
    // Only the row vocabulary, so panels/toolbars that are
    // present in both snapshots cannot skew the difference.
    if (value.startsWith('row-') || value.startsWith('chip-')) names.add(value);
  }
  return names;
}
