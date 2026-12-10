import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_utils/render_fixtures.dart';

// The host/sibling CONTRACT of the pinned chrome, from review
// findings UI1-05 (an unbounded host must never be pinned) and
// UI1-06 (the keys and their geometric order survive the two
// shapes), plus `ui-1-fixes` items 4 and 6 (the fallback row ORDER
// equals the shipped pre-`85a4ead` one, and the technical-details
// disclosure renders EXACTLY ONCE per shape).
//
// The shipped sequence was read from
// `git show 85a4ead:packages/aiset_flutter/lib/src/widgets/aiset_editor.dart`:
// :781-851 the operation panels, :852 `_StatusLine`, :853
// `_StatusChips`, :858 `_SearchPanel` (field AND results in
// ONE slot), :871 `_ConflictBanner`, :877 `_DraftPanel`, :884
// `_DiagnosticsPanel`, :892 `_DocumentBanner`, :900
// `_TechnicalDetailsToggle`, then the tree rows. The split turns that
// ONE `_SearchPanel` slot into the field bar immediately followed by
// the results.
//
// ui-r2b (`proposal_ui_update1.md` §7, `local_aiset_bug_report2.md`
// §AISET-5) moved ONE member of that stack, and the order
// asserted below is DERIVED from that change rather than
// read off the running build:
//
//  * §7 says `Details`/`Hide details` "moves the technical-details toggle
//    out of the tree body into this row", where "this row" is the
//    `Validate · Apply · Discard · Reload · Details` + `Tools…`
//    command run (§0/R4) — the row that
//    occupies the TOOLBAR slot;
//  * the toolbar's slot is fixed by the shipped geometry this file was
//    written against: `aiset_editor.dart` builds
//    `Column([toolbar, body…])`, i.e. the command run is ABOVE
//    every operation panel, the status line and chips, the
//    search surface and the banners, in BOTH shapes
//    (report2/AISET-5 names it as the first pinned
//    row and §0/R2 pins it);
//  * therefore the disclosure takes the TOOLBAR's slot and
//    LOSES its :900 slot. In the fallback it is the FIRST row
//    of the stack rather than the last one before the tree; in the
//    pinned shape it is in uncapped pinned row 1, i.e. ABOVE the
//    capped band (row 2) and above the search field bar (row 3).
//  * the :900 slot itself is simply gone — no other
//    member moves into it, so every other pair keeps the shipped
//    order in both shapes.
//
// What AISET-5's sentence "a view command is chrome,
// not tree content" MEANS is unchanged by that move and is still
// the point of FO-01/FO-02: the disclosure is in pinned chrome, it
// renders EXACTLY ONCE, it never scrolls with the tree, and it stays
// above the first section row. Only WHICH pinned row holds it changed,
// so the geometric claims are restated, not dropped.
//
// Order is asserted on PAINTED TOPS of the keyed surfaces, not
// on a widget list: the row groups (`_StatusLine`,
// `_StatusChips`, `_ConflictBanner`, `_TechnicalDetailsToggle`)
// carry their keys on a DESCENDANT, so the only honest
// statement of "what a reader sees in what order" is the geometry.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Finder key(String name) =>
      find.byKey(ValueKey<String>(name), skipOffstage: false);

  /// The keyed surfaces, sorted by their painted
  /// top. A uniform scroll offset shifts every top equally, so the
  /// ORDER this returns is stable even after the driver
  /// scrolled something into view.
  List<String> orderByName(WidgetTester tester, List<String> names) {
    final pairs = <MapEntry<String, double>>[];
    for (final name in names) {
      expect(key(name), findsOneWidget,
          reason: '`$name` must be mounted for the order to be a statement '
              'about the shipped sequence');
      pairs.add(MapEntry(name, tester.getRect(key(name)).top));
    }
    pairs.sort((a, b) => a.value.compareTo(b.value));
    return pairs.map((e) => e.key).toList();
  }

  /// The controller over a document that is INVALID ON DISK.
  ///
  /// `AisetBootstrap` refuses such a document by design (the shipped
  /// 3b finding F2), so this is the exact idiom
  /// `editor_search_status_test.dart` uses for the same state:
  /// register the bad store, `load` it, hand the snapshot to the
  /// controller. Dropping the descriptor's `required`
  /// `/must` leaf from the document gives
  /// `loadedFrom: 'invalid'` and `invalidReason: 'required at
  /// /must'`, i.e. `_invalidOwnership` answers `banner` and
  /// `bannerShowsInvalid` (`aiset_editor.dart:1036`) is
  /// TRUE — the only way to mount `_DocumentBanner`, the
  /// third member of `documentRows` (`:1272`).
  Future<AisetEditorController> openInvalidOnDiskController() async {
    final service = AisetService();
    service.register(AisetDocumentRegistration(
      documentId: 'cfg',
      storage: AisetMemoryStorage(
          initialText: kSixLeafDocument.replaceFirst('must: 1,', '')),
      descriptorSource: kRenderDescriptor,
    ));
    final snapshot = await service.load('cfg', principal: Principal.demo());
    expect(snapshot.invalidOnDisk, isTrue,
        reason: 'precondition: the fixture must be invalid ON DISK, or '
            '`bannerShowsInvalid` is false and the banner assertion that '
            'needs this controller is vacuous');
    return AisetEditorController(
      service: service,
      documentId: 'cfg',
      principal: Principal.demo(),
      snapshot: snapshot,
    );
  }

  Future<AisetEditorController> pumpEditor(
    WidgetTester tester, {
    required double width,
    required double height,
    AisetMemoryStorage? store,
    AisetEditorController? controller,
    Widget Function(AisetEditor editor)? host,
  }) async {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final editorController =
        controller ?? await openRenderController(store: store);
    final editor = AisetEditor(controller: editorController);
    await tester.pumpWidget(MediaQuery(
      // `fromView`, not a bare `MediaQueryData`: the bare form
      // REPLACES the scope, `MediaQuery.size` becomes
      // `Size.zero` and `AisetEditorPanel.heightForViewport` caps every
      // operation panel to 0 px — a shape no host has.
      data: MediaQueryData.fromView(tester.view),
      child: host == null ? editor : host(editor),
    ));
    await tester.pump();
    return editorController;
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
    }
  }

  bool pinned(WidgetTester tester) =>
      key('aiset-editor-chrome').evaluate().isNotEmpty;

  Future<void> tapPresent(WidgetTester tester, String name) async {
    if (key(name).evaluate().isEmpty) return;
    await tester.ensureVisible(key(name));
    await settle(tester);
    await tester.tap(key(name), warnIfMissed: false);
    await settle(tester);
  }

  /// STATE A — the surfaces a REFUSED APPLY mounts: a staged
  /// operation (the draft panel and the dirty chip), a typed query
  /// (the field bar's clear command and its hit list) and a
  /// REVISION_CONFLICT from applying over an external write to a
  /// DIFFERENT pointer (the conflict banner).
  ///
  /// The conflict and the diagnostics list CANNOT be on
  /// screen at once: a staged value invalid enough to give
  /// Validate an issue makes Apply a
  /// VALIDATION_ERROR (not a conflict), and a valid
  /// staged value gives Validate zero issues. So the shipped
  /// sequence is asserted over two reachable states, A and
  /// B, that share the status/chips/field/results/draft/
  /// disclosure prefix.
  Future<void> fillConflictSlots(WidgetTester tester,
      AisetEditorController controller, AisetMemoryStorage store) async {
    await controller.stageOperation(const AisetOperation(
        kind: AisetOperationKind.set, path: '/ui/volume', valueText: '4'));
    await settle(tester);
    await tapPresent(tester, 'toolbar-validate');
    await tester.enterText(key('search-field'), 'volume');
    await settle(tester);
    store.writeExternally(
        kSixLeafDocument.replaceFirst('voice: null', 'voice: "finn"'));
    await settle(tester);
    await tapPresent(tester, 'toolbar-apply');
    await tester.pump(const Duration(seconds: 1));
    await settle(tester);
    expect(controller.conflict, isNotNull,
        reason: 'precondition: the Apply must be refused with a conflict so '
            'the banner slot is live');
    expect(key('conflict-title'), findsOneWidget);
    expect(key('toolbar-status'), findsOneWidget,
        reason: 'the status line is the refused command\'s own line');
  }

  /// STATE B — the surfaces a FAILED VALIDATION mounts:
  /// a staged minimum violation (the draft panel, the
  /// diagnostics panel and its issue), plus the
  /// typed query and its hit list.
  Future<void> fillDiagnosticsSlots(WidgetTester tester,
      AisetEditorController controller) async {
    await controller.stageOperation(const AisetOperation(
        kind: AisetOperationKind.set, path: '/ui/volume', valueText: '-5'));
    await settle(tester);
    await tapPresent(tester, 'toolbar-validate');
    await tester.enterText(key('search-field'), 'volume');
    await settle(tester);
    expect(key('diagnostics-panel'), findsOneWidget,
        reason: 'precondition: the validation issue must be listed');
  }

  /// The order-sensitive surfaces of state A.
  ///
  /// §7's move is inside this list, not beside it: the
  /// disclosure is one of the command run's controls (see the file
  /// header for the derivation), so it takes the TOOLBAR's slot at the
  /// HEAD of the stack and every other pair keeps its shipped
  /// order.
  const List<String> kSequenceA = <String>[
    'details-technical-toggle',
    'toolbar-status',
    'status-chips',
    'search-panel',
    'search-results',
    'conflict-title',
    'draft-panel',
  ];

  /// The order-sensitive surfaces of state B.
  const List<String> kSequenceB = <String>[
    'details-technical-toggle',
    'toolbar-status',
    'status-chips',
    'search-panel',
    'search-results',
    'draft-panel',
    'diagnostics-panel',
  ];

  // -- FO-01: the fallback keeps the shipped order -------------------

  group('FO-01 the fallback shape stacks the shipped order, with §7\'s '
      'disclosure in the toolbar slot', () {
    testWidgets('in the REFUSED-APPLY state the stack is exactly '
        'technical-details toggle (in the command run) → status line → '
        'chips → search FIELD → search RESULTS → conflict banner → draft → '
        'tree rows (item 4, as amended by §7)', (tester) async {
      final store = AisetMemoryStorage(initialText: kSixLeafDocument);
      final controller = await pumpEditor(tester,
          width: 360, height: 240, store: store);
      expect(pinned(tester), isFalse,
          reason: 'precondition: a 360×240 compact surface is BELOW the '
              'pinning floor, so this measures the FALLBACK stack');
      await fillConflictSlots(tester, controller, store);

      expect(orderByName(tester, kSequenceA),
          containsAllInOrder(kSequenceA),
          reason: 'the fallback order is the shipped one with exactly §7\'s '
              'one change: the disclosure left its :900 slot and took the '
              'command run\'s, which is the FIRST row of the stack, so it '
              'precedes the status line (:852) and its chips (:853); the '
              'status line and its chips still sit above the search '
              'surface, the field bar is still immediately followed by its '
              'hit list (the two halves of the old single `_SearchPanel`, '
              'in the old slot), then the conflict banner (:871), the '
              'draft panel (:877) and the rows');

      // The clause :900 was really about survives unchanged: a
      // view command that reads as TREE content is the defect
      // AISET-5 names. The disclosure is still ABOVE every
      // section row — now by a whole chrome band instead of by
      // one row — and it is still not one of the tree's own rows.
      final toggleTop = tester.getRect(key('details-technical-toggle')).top;
      final firstRowBelow =
          tester.getRect(find
              .descendant(
                  of: key('aiset-editor-body'), matching: key('node-row:/ui'))
              .first)
          .top;
      expect(firstRowBelow, greaterThan(toggleTop),
          reason: 'the disclosure comes before the section rows, as shipped');
      // And the move did not make it TREE content: the toolbar is the
      // scroller's first child and the body is its second, so the
      // disclosure sits OUTSIDE `aiset-editor-body`. This is the
      // same "chrome, not content" statement the pinned
      // shape makes by keeping the disclosure out of the tree
      // viewport (FO-02), expressed in the one shape where
      // everything shares a single scroller.
      expect(
          find
              .descendant(of: key('aiset-editor-body'),
                  matching: key('details-technical-toggle'))
              .evaluate()
              .isEmpty,
          isTrue,
          reason: 'the disclosure belongs to the command run, not to the '
              'body column: §7 moved it out of the tree, and the '
              'fallback must show that too (AISET-5)');
    });

    testWidgets('in the FAILED-VALIDATION state the stack is exactly '
        'technical-details toggle (command run) → status line → chips → '
        'search FIELD → search RESULTS → draft → diagnostics → tree rows '
        '(item 4, as amended by §7)', (tester) async {
      final store = AisetMemoryStorage(initialText: kSixLeafDocument);
      final controller = await pumpEditor(tester,
          width: 360, height: 240, store: store);
      expect(pinned(tester), isFalse,
          reason: 'precondition: the fallback shape');
      await fillDiagnosticsSlots(tester, controller);

      expect(orderByName(tester, kSequenceB),
          containsAllInOrder(kSequenceB),
          reason: 'the draft panel (:877) precedes the diagnostics list '
              '(:884) and both precede the rows, as shipped; the '
              'disclosure (:900) left the stack for the command run, '
              'which is the first row of it — §7 moved the control, '
              'it did not re-order the document panels');
    });

    testWidgets('the search FIELD is never placed between the banners and '
        'the rest: it sits directly above its own RESULTS (the '
        'split, not a re-order)', (tester) async {
      final store = AisetMemoryStorage(initialText: kSixLeafDocument);
      final controller = await pumpEditor(tester,
          width: 360, height: 240, store: store);
      await fillConflictSlots(tester, controller, store);
      final order = orderByName(tester, kSequenceA);
      final fieldIndex = order.indexOf('search-panel');
      final resultsIndex = order.indexOf('search-results');
      expect(resultsIndex, fieldIndex + 1,
          reason: 'the old single `_SearchPanel` slot became the '
              'field bar IMMEDIATELY followed by the hit list — nothing is '
              'interleaved between them: $order');
      // The field is NOT pushed down into the
      // conflict/draft/diagnostics run, which was the
      // pre-fix fallback shape.
      final conflictIndex = order.indexOf('conflict-title');
      expect(conflictIndex, greaterThan(resultsIndex),
          reason: 'the conflict banner is AFTER the whole search surface, '
                  'as it was at :871 — the fallback must not '
                  'strand the field mid-banners: $order');
    });

    testWidgets('the field is above its results and BOTH are '
        'inside the one scroller (the split keeps the panel '
        'slot)', (tester) async {
      final store = AisetMemoryStorage(initialText: kSixLeafDocument);
      final controller = await pumpEditor(tester,
          width: 360, height: 240, store: store);
      await tester.enterText(key('search-field'), 'volume');
      await settle(tester);

      expect(key('search-panel'), findsOneWidget,
          reason: '`search-panel` is the field bar: a host that addressed the '
              'old panel still addresses the thing it can act on');
      expect(key('search-results'), findsOneWidget);
      expect(
          find
              .descendant(
                  of: key('aiset-editor-scroll'), matching: key('search-panel'))
              .evaluate()
              .isNotEmpty,
          isTrue,
          reason: 'the fallback has NO pinned chrome: the field bar is inside '
              '`aiset-editor-scroll` too');
      expect(
          find
              .descendant(
                  of: key('aiset-editor-scroll'),
                  matching: key('search-results'))
              .evaluate()
              .isNotEmpty,
          isTrue);
      expect(
          tester.getRect(key('search-panel')).bottom,
          lessThanOrEqualTo(
              tester.getRect(key('search-results')).top + 0.01),
          reason: 'bar above results in BOTH shapes');
      expect(controller.search('volume').hits.map((h) => h.path),
          contains('/ui/volume'),
          reason: 'the painted hit list answers the controller, not a second '
              'query of its own (SEC-01: no second filtering)');
    });

    testWidgets('the search results HEADER wraps instead of '
        'overflowing at every scale of the acceptance grid (item 2, the '
        'horizontal sibling of UI1-01/UI1-02)', (tester) async {
      for (final width in <double>[360, 1280]) {
        for (final scale in <double>[1.0, 2.0, 2.75, 3.0, 4.0]) {
          for (final height in <double>[260, 760]) {
            tester.view.physicalSize = Size(width, height);
            tester.view.devicePixelRatio = 1.0;
            final controller = await openRenderController();
            await tester.pumpWidget(MediaQuery(
              data: MediaQueryData.fromView(tester.view)
                  .copyWith(textScaler: TextScaler.linear(scale)),
              child: AisetEditor(controller: controller),
            ));
            await tester.pump();
            await tester.enterText(key('search-field'), 'volume');
            await settle(tester);
            expect(key('search-results-title'), findsOneWidget);
            expect(tester.takeException(), isNull,
                reason: 'the results header line must reflow into the '
                    'form width at $scale× on '
                    '${width.toInt()}×${height.toInt()}');
          }
        }
      }
    });
  });

  // -- FO-02: the pinned shape's contract ----------------------------

  group('FO-02 the pinned shape keeps the host-addressable surfaces', () {
    testWidgets('`search-panel`, `search-results` and the chrome band exist, '
        'the band is ABOVE `aiset-editor-scroll`, and the band owns '
        '`aiset-editor-chrome-scroll` (UI1-06)', (tester) async {
      final store = AisetMemoryStorage(initialText: kSixLeafDocument);
      final controller = await pumpEditor(tester,
          width: 1280, height: 900, store: store);
      await fillConflictSlots(tester, controller, store);
      expect(pinned(tester), isTrue,
          reason: 'precondition: a 1280×900 desktop surface is pinned');

      for (final name in <String>[
        'search-panel',
        'search-results',
        'search-results-title',
        'aiset-editor-chrome',
        'aiset-editor-chrome-scroll',
        'aiset-editor-scroll',
        'aiset-editor-body',
        'aiset-editor-tree',
        'details-technical-toggle',
      ]) {
        expect(key(name), findsOneWidget,
            reason: '`$name` is a host-addressable surface of the pinned '
                'layout and must survive the split');
      }

      final band = tester.getRect(key('aiset-editor-chrome'));
      final field = tester.getRect(key('search-panel'));
      final toggle = tester.getRect(key('details-technical-toggle'));
      final tree = tester.getRect(key('aiset-editor-scroll'));
      // The pinned stacking order, DERIVED from the design rather than
      // read off the build (§0/R2 + report2/AISET-5 + §7):
      //   row 1  the command run — uncapped, never scrolled, and
      //          since §7 it CARRIES the technical-details disclosure;
      //   row 2  the capped band (panels, status line/chips, conflict);
      //   row 3  the search FIELD bar, uncapped;
      //   then   the tree viewport, the only thing that scrolls.
      // So the disclosure is pinned by being in the FIRST
      // row, which is what AISET-5's "a view command
      // is chrome, not tree content" always meant. The claim this
      // case made before §7 — "the disclosure is pinned AFTER the field
      // bar" — was about WHICH uncapped row held it, and §7
      // changed that row. It is restated, not dropped: the
      // disclosure is still above the band, above the
      // field, above the tree, and never inside the scroller.
      expect(band.top, lessThan(tree.top),
          reason: 'the capped band is chrome, above the scrolling tree');
      expect(toggle.top, lessThan(band.top),
          reason: 'the disclosure is in the command run, the FIRST pinned '
              'row, so it is above the capped band (§7 + R2)');
      expect(field.top, greaterThanOrEqualTo(band.bottom - 0.01),
          reason: 'the field bar is BELOW the band and still above the '
              'tree: the pinned stack is run → band → field → tree');
      expect(band.top, lessThan(field.top),
          reason: 'and the band is above the field bar: the order is '
              'strict, not merely non-overlapping');
      expect(toggle.bottom, lessThanOrEqualTo(field.top + 0.01),
          reason: 'a view command pinned in row 1 is on screen whatever '
              'row 2 and row 3 hold (report2/AISET-5: a view command is '
              'chrome, not tree content)');
      expect(toggle.bottom, lessThanOrEqualTo(tree.top + 0.01),
          reason: 'and it is before the tree viewport starts');
      expect(
          find
              .descendant(of: key('aiset-editor-scroll'),
                  matching: key('details-technical-toggle'))
              .evaluate()
              .isEmpty,
          isTrue,
          reason: 'the disclosure is NOT in the scrolling viewport '
              'in either shape: §7 moved it out of the tree, and '
              'pinning it in the command run is what keeps AISET-5 '
              'from coming back');

      expect(
          find
              .descendant(
                  of: key('aiset-editor-chrome'),
                  matching: key('aiset-editor-chrome-scroll'))
              .evaluate()
              .isNotEmpty,
          isTrue,
          reason: '`aiset-editor-chrome-scroll` is the band\'s OWN viewport, '
              'inside the capped box');
      expect(
          find
              .descendant(of: key('aiset-editor-scroll'),
                  matching: key('search-results'))
              .evaluate()
              .isNotEmpty,
          isTrue,
          reason: 'the hit list is TREE content: the field is pinned, '
              'the list keeps its own room (the documented '
              'AISET-1 DECISION)');
      expect(
          find
              .descendant(of: key('aiset-editor-chrome'),
                  matching: key('conflict-title'))
              .evaluate()
              .isNotEmpty,
          isTrue,
          reason: 'the conflict banner joins the capped band when pinned (its '
              'two actions are commands, and the band cap plus its own '
              'scroll is what keeps a big banner from taking the tree '
              'viewport)');
    });

    testWidgets('the disclosure renders EXACTLY ONCE on a pinned surface, is not '
        'inside the tree scroll, and still works (item 6)',
        (tester) async {
      await pumpEditor(tester, width: 1280, height: 900);
      expect(key('details-technical-toggle'), findsOneWidget,
          reason: 'chrome AND tree content would be two boxes under one key: a '
              'duplicated affordance a host cannot '
              'disambiguate');
      expect(
          find
              .descendant(
                  of: key('aiset-editor-scroll'),
                  matching: key('details-technical-toggle'))
              .evaluate()
              .isEmpty,
          isTrue,
          reason: 'in the pinned shape the disclosure is chrome, so it must not '
              'also be tree content');
      await tester.tap(key('details-technical-toggle'));
      await settle(tester);
      expect(key('row-key:/ui/volume'), findsOneWidget,
          reason: 'the pinned disclosure opens the technical key line in the '
              'rows below it — the control is live, not a second copy of '
              'a dead one');
    });

    testWidgets('every scrolling surface of the pinned shape is present, '
        'so no feature is reachable in only one shape (the item-1 '
        'regression the resume point had)', (tester) async {
      final store = AisetMemoryStorage(initialText: kSixLeafDocument);
      final controller = await pumpEditor(tester,
          width: 1280, height: 900, store: store);
      await fillDiagnosticsSlots(tester, controller);
      expect(pinned(tester), isTrue);
      // Pinned: the hit list, the draft panel and the diagnostics
      // panel are all INSIDE the tree scroll, in the shipped
      // relative order.
      for (final name in <String>[
        'search-results',
        'draft-panel',
        'diagnostics-panel',
      ]) {
        expect(
            find
                .descendant(
                    of: key('aiset-editor-scroll'), matching: key(name))
                .evaluate()
                .isNotEmpty,
            isTrue,
            reason: '`$name` must be inside the pinned shape\'s scrolling '
                'body: dropping it there makes the feature '
                'unreachable on every desktop surface');
      }
      expect(
          orderByName(tester, <String>[
            'search-results',
            'draft-panel',
            'diagnostics-panel',
          ]),
          containsAllInOrder(<String>[
            'search-results',
            'draft-panel',
            'diagnostics-panel',
          ]),
          reason: 'inside the tree scroll the order is the shipped one: hits '
              'under the field, then the draft, then the diagnostics');
      expect(
          tester
              .getRect(key('aiset-editor-scroll'))
              .height,
          greaterThanOrEqualTo(120 - 0.01),
          reason: 'the tree viewport keeps its floor');
    });

    testWidgets('the FOURTH scrolling surface — the document '
        '`_DocumentBanner` (`aiset-editor-banner`) — is inside the pinned '
        'body too, in the shipped slot (the exact ARCH-REG '
        'defect class, pinned on the PINNED shape)', (tester) async {
      // The case above pins three of the four things ARCH-REG was
      // about. The fourth is the invalid-document banner
      // (`_DocumentBanner`, key `aiset-editor-banner`, the third
      // member of `documentRows` at :1272, gated by
      // `bannerShowsInvalid`). It needs a document that is
      // INVALID ON DISK to exist at all, which is why the
      // other cases never see it — and why nothing pinned it on
      // this shape: the only shipped assertions about the banner
      // (`editor_search_status_test`, `editor_tree_rendering_test`)
      // pump a 1280×8000 surface, i.e. the FALLBACK.
      final controller = await openInvalidOnDiskController();
      await pumpEditor(tester,
          width: 1280, height: 900, controller: controller);
      expect(pinned(tester), isTrue,
          reason: 'precondition: this is the PINNED shape — the shape '
              'the banner had never been pinned on');
      expect(controller.snapshot!.invalidOnDisk, isTrue,
          reason: 'precondition: the banner is gated by '
              '`bannerShowsInvalid`, which needs an invalid-on-disk '
              'snapshot');
      // Drive the other three scrolling slots on the SAME surface, so
      // the four are on screen together and their order is a statement
      // about the shipped sequence rather than four separate claims.
      await controller.stageOperation(const AisetOperation(
          kind: AisetOperationKind.set, path: '/ui/volume', valueText: '-5'));
      await settle(tester);
      await tapPresent(tester, 'toolbar-validate');
      await tester.enterText(key('search-field'), 'volume');
      await settle(tester);

      for (final name in <String>[
        'search-results',
        'draft-panel',
        'diagnostics-panel',
        'aiset-editor-banner',
      ]) {
        expect(
            find
                .descendant(
                    of: key('aiset-editor-scroll'), matching: key(name))
                .evaluate()
                .isNotEmpty,
            isTrue,
            reason: '`$name` must be inside the pinned shape\'s scrolling '
                'body: dropping it there — which is exactly '
                'what ARCH-REG did to `documentRows` — makes the '
                'feature unreachable on every desktop surface');
      }
      expect(
          orderByName(tester, <String>[
            'search-results',
            'draft-panel',
            'diagnostics-panel',
            'aiset-editor-banner',
            'node-row:/ui',
          ]),
          containsAllInOrder(<String>[
            'search-results',
            'draft-panel',
            'diagnostics-panel',
            'aiset-editor-banner',
            'node-row:/ui',
          ]),
          reason: 'the banner keeps its shipped slot (:892): '
              'after the diagnostics list (:884) and before the section '
              'rows — the same relative order the fallback '
              'case FO-01 pins');
      expect(
          find.text(controller.snapshot!.invalidReason), findsOneWidget,
          reason: 'the banner that is mounted says the SNAPSHOT\'s own '
              'invalid reason: it is the real surface, not a '
              'coincidentally-keyed box');
      expect(tester.takeException(), isNull,
          reason: 'the worst document state on the pinned shape '
              'still lays out');
    });
  });

  // -- FO-03: UI1-05, an unbounded host is never pinned ---------------

  group('FO-03 an unbounded-height host keeps the shipped one-scroller shape '
      'and lays out without an exception (UI1-05)', () {
    testWidgets('the editor inside a `Column` inside its host\'s own '
        'page scroller: chrome ABSENT, `aiset-editor-scroll` present, no '
        'exception', (tester) async {
      final store = AisetMemoryStorage(initialText: kSixLeafDocument);
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final controller = await openRenderController(store: store);
      // The host shape the report describes: the editor is a child
      // of a `Column` that itself scrolls, so `LayoutBuilder` sees
      // `maxHeight: Infinity`.
      await tester.pumpWidget(MediaQuery(
        data: MediaQueryData.fromView(tester.view),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: SingleChildScrollView(
            key: const ValueKey<String>('host-scroll'),
            child: Column(
              children: [
                const SizedBox(height: 40),
                AisetEditor(controller: controller),
              ],
            ),
          ),
        ),
      ));
      await tester.pump();

      expect(tester.takeException(), isNull,
          reason: 'pinning an unbounded surface is the classic '
              '"RenderFlex children have non-zero flex but incoming '
              'height constraints are unbounded" error; the '
              'editor must fall back instead');
      expect(pinned(tester), isFalse,
          reason: '`aiset-editor-chrome` is a pinned-layout surface, and an '
              'unbounded host gives the editor no viewport to pin against');
      expect(key('aiset-editor-scroll'), findsOneWidget,
          reason: 'the shipped single scroller is the fallback shape');
      expect(
          find
              .descendant(
                  of: key('host-scroll'), matching: key('aiset-editor-scroll'))
              .evaluate()
              .isNotEmpty,
          isTrue,
          reason: 'the whole editor really is inside the host\'s scroller');
      // Nothing is lost by the fallback: every entry point exists.
      for (final name in <String>[
        'toolbar-validate',
        'search-field',
        'details-technical-toggle',
      ]) {
        expect(key(name), findsOneWidget,
            reason: '`$name` is reachable in the unbounded-host shape');
      }
    });

    testWidgets('the same unbounded host with a draft, a status line and a '
        'typed query still throws no exception (the band cap is never applied '
        'to infinity)', (tester) async {
      final store = AisetMemoryStorage(initialText: kSixLeafDocument);
      tester.view.physicalSize = const Size(360, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final controller = await openRenderController(store: store);
      // The host `Column` is itself inside a
      // scroller: a bare Column of a fixed height would
      // overflow on the HOST side once the editor's natural
      // height exceeds it, which is the host's own layout
      // error and not something the editor can be asked to
      // survive. What this pins is the editor's
      // unbounded `maxHeight`.
      await tester.pumpWidget(MediaQuery(
        data: MediaQueryData.fromView(tester.view),
        child: SingleChildScrollView(
          child: Column(
            children: [AisetEditor(controller: controller)],
          ),
        ),
      ));
      await tester.pump();
      await fillConflictSlots(tester, controller, store);
      expect(pinned(tester), isFalse,
          reason: 'an unbounded surface never pins whatever the state');
      expect(key('aiset-editor-chrome'), findsNothing);
      expect(tester.takeException(), isNull,
          reason: 'the worst chrome state under an unbounded host still '
              'lays out as the shipped one scroller');
    });
  });
}
