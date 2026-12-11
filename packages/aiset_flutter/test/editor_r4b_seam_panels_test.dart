import 'dart:async' show Completer;

import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart'
    show AisetEditor, AisetEditorController;
import 'package:aiset_flutter/l10n/app_localizations.dart'
    show AppLocalizations;
import 'package:aiset_flutter/src/widgets/export_panel.dart'
    show AisetSinkOutcome;
import 'package:aiset_flutter/src/widgets/import_panel.dart'
    show AisetImportSourceResult;
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_utils/l10n_goldens.dart';
import 'test_utils/render_fixtures.dart';
import 'test_utils/tools_menu.dart';

// ui-r4b (`proposal_ui_update1.md` §9/§10, coordinator ruling `UIR4-F1`): the
// three operation panels are PRESENTED through the §2 seam.
//
// WHAT THE RULING MAKES TESTABLE, and so what this file is for. `ExportPanel`,
// `ImportPanel` and `LkgPanel` are now BODIES; the scaffold (the title, the
// bounded scroll, the `panelClose` affordance) is supplied to
// `AisetChrome.presentPanel` by the mount sites in `aiset_editor.dart`.
// Therefore:
//
//  * On the INLINE path (§2 path 3) the seam's own `build` issues the very
//    `AisetEditorPanel(titleText, hintText, body, onClose)` call the panels used
//    to make, with the same arguments — so a bare host's rendering is
//    byte-identical BY CONSTRUCTION. The `INLINE` group proves that
//    structurally: the shipped `panel*` keys are present, the seam's `chrome-*`
//    keys are NOT, and the title text is the panel's own ARB resource read
//    through the scaffold-owned key.
//  * On a HOST path the same body floats on the host's route and the body's
//    `State` lives inside the route page. §15's residual risk is exactly
//    there, so the `FLOAT`/`ONCE`/`HANDOFF`/`PHASE` groups pin it: one surface,
//    the keyboard wall, an `initState`-during-build side effect running EXACTLY
//    ONCE across the one-frame deferred mount, the §D4 LKG→Import hand-off, and
//    a phase transition settling INSIDE the mounted surface (the R2A-L3 rule
//    that the page binds a closure to the mount state, not a field copy).
//
// WHY NO `package:flutter/material.dart` IMPORT APPEARS HERE. That
// library is itself `@Deprecated` in the pinned SDK, so importing it is one
// `deprecated_member_use` and this package's analyzer budget is exactly
// 26 (the seam's library doc explains why the library may not spend it either).
// The host shape that selects §2 path 1 is the one
// `chrome_presentation_seam_test.dart` proves: a
// `Localizations(delegates: AppLocalizations.localizationsDelegates)` scope —
// which carries a `MaterialLocalizations`-typed delegate — above a
// `Navigator`. Real Material chrome, zero Material imports.
//
// THE SETTLE IDIOM is the suite family's bounded pump drain, never
// `pumpAndSettle`: a floating surface owns a live 200 ms transition, and the
// editor's reveal-highlight timer would keep a settle loop running.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // -- fixtures ----------------------------------------------------------------

  /// A document [kRenderDescriptor] accepts, carrying one distinctive
  /// value in `extra`.
  String docWith(String extraValue) => kSixLeafDocument.replaceFirst(
      'profiles: { p1: 2 },', 'extra: "$extraValue",\n  profiles: { p1: 2 },');

  /// The recovered copy's distinctive value, and the adapter token whose
  /// bounded tail §D4 puts into the Import source label. `abcd1234` is what
  /// `lkgShortRevision` answers for [kLkgToken], and
  /// `editor_ui5_lkg_test.dart` UI5-04 pins the same pairing.
  const String kLkgMarkerValue = 'lkg-r4b-9q';
  const String kLkgToken = 'sha256:lkg-token-abcd1234';
  const String kLkgDoc = '''
{
  ui: { volume: 0, voice: null, sound: false },
  api: { token: "other-token", host: "" },
  pinned: "fixed",
  locked: "as-shipped",
  must: 1,
  tags: ["alpha"],
  profiles: { p1: 2 },
  extra: "$kLkgMarkerValue",
}
''';

  /// How many times the LKG seam was consulted (the
  /// residual-risk (a) witness: `initState` runs the query, so a second
  /// `initState` on the deferred-mount frame would show up HERE).
  int seamCalls = 0;

  /// When set, the LKG seam waits on it — the way
  /// `R4B-PHASE-01` holds the panel in `_LkgPhase.loading`.
  Completer<AisetStoredDocument>? seamGate;

  /// The `recovered` answer of the LKG seam.
  Future<AisetStoredDocument> recoveredSeam() async {
    seamCalls++;
    final gate = seamGate;
    if (gate != null) await gate.future;
    return const AisetStoredDocument(
        sourceText: kLkgDoc, revision: kLkgToken, loadedFrom: 'lkg');
  }

  /// A service over an LKG-capable store + [kRenderDescriptor] + the
  /// counted LKG seam, and the controller the editor renders.
  ///
  /// The wrapper is not decoration: `AisetMemoryStorage` declares
  /// `loadLkg: false`, and amendment 11's capability honesty would then make
  /// the panel answer `unavailable` WITHOUT ever consulting the seam —
  /// which would make every §D4 assertion below about nothing at all.
  /// (Same wrapper shape as `editor_ui5_lkg_test.dart`'s `_LkgStorage`.)
  Future<AisetEditorController> controllerFor({
    String document = kSixLeafDocument,
  }) async {
    final service = AisetService()
      ..register(AisetDocumentRegistration(
        documentId: 'cfg',
        storage: _LkgStorage(AisetMemoryStorage(initialText: document)),
        descriptorSource: kRenderDescriptor,
        lastKnownGood: recoveredSeam,
      ));
    return AisetEditorController(
      service: service,
      documentId: 'cfg',
      principal: Principal.demo(),
      snapshot: await service.load('cfg', principal: Principal.demo()),
    );
  }

  Finder key(String keyName) =>
      find.byKey(ValueKey<String>(keyName), skipOffstage: false);

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  String textOf(WidgetTester tester, String keyName) =>
      tester.widget<Text>(key(keyName)).data!;

  String textUnder(WidgetTester tester, String keyName) => tester
      .widget<Text>(
          find.descendant(of: key(keyName), matching: find.byType(Text)))
      .data!;

  /// The merged-candidate buffer the Import review shows read-only.
  String candidateText(WidgetTester tester) =>
      tester.widget<EditableText>(key('import-candidate-body')).controller.text;

  /// Sets the viewport. A bare `MediaQueryData` zeroes `size` and caps every
  /// panel to 0 px, which is the trap the suite family documents.
  void stage(WidgetTester tester, {Size size = const Size(1280, 900)}) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  /// §2 path 3's host: the editor pumped BARE. `AisetEditor`
  /// installs its own host basics, and the seam reads its mode from the
  /// OWNER's context, which sits ABOVE that theatre, so the mode is
  /// `inline` — the shape §2's "renders bare" guarantee is about.
  Future<void> pumpBare(WidgetTester tester, Widget editor) async {
    await tester.pumpWidget(editor);
    await tester.pump();
    await settle(tester);
  }

  /// §2 path 1's host: Material chrome + a real route stack. The
  /// editor is the ROUTE CONTENT, so a `hostDialog` presentation is pushed on
  /// this `Navigator`.
  Future<void> pumpHost(WidgetTester tester, Widget editor) async {
    await tester.pumpWidget(Localizations(
      locale: const Locale('en'),
      delegates: AppLocalizations.localizationsDelegates,
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Navigator(
          onGenerateRoute: (RouteSettings settings) => PageRouteBuilder<void>(
            settings: settings,
            pageBuilder: (BuildContext context, _, _) => editor,
          ),
        ),
      ),
    ));
    await tester.pump();
    await settle(tester);
  }

  /// The seam's surface key for one presented panel (its `keyName`
  /// is the §7 command key, which is what makes the address stable).
  String surfaceKey(String commandKeyName) => 'chrome-panel:$commandKeyName';

  /// The seam's close affordance inside that surface.
  String closeKey(String commandKeyName) => 'chrome-close:$commandKeyName';

  // -- §9 inline byte-identity (acceptance 5) ---------------------------------

  group('the inline path renders the shipped scaffold, unchanged', () {
    /// The structural proof, run over all three panels. Each is opened
    /// through the REAL `Tools…` command inside a bare `AisetEditor`.
    ///
    /// WHAT each half asserts, and why it is load-bearing:
    ///  * `panel` + `panel-title` + `panel-body` + `panel-close` PRESENT — those
    ///    are the SHARED scaffold's own keys (`editor_panel.dart`), so the
    ///    scaffold really wraps the body;
    ///  * the body key PRESENT and a DESCENDANT of `panel-body` — the seam
    ///    put the body in the scaffold's body slot, not beside it;
    ///  * `chrome-panel:` / `chrome-title:` / `chrome-close:` / `chrome-mount`
    ///    ABSENT — the seam added no floating chrome and no inline layout of its
    ///    own (§2 path 3), and a nested second scaffold is impossible;
    ///  * the title TEXT, read through the scaffold-owned `panel-title`,
    ///    is the panel's ARB resource, i.e. the `titleText` the editor handed the
    ///    seam reached the scaffold.
    ///
    /// ANTI-VACUITY (acceptance 11). This whole group is the
    /// mutation catch: reverting one mount site to the pre-r4b
    /// `ExportPanel(...)`-renders-its-own-scaffold shape keeps
    /// `panel-title`/`panel-close`/`export-panel` green, so it could not be
    /// the only evidence; and replacing the site with a bare
    /// `ExportPanel` body (no scaffold at all) kills `panel`,
    /// `panel-title` and `panel-close` here. The pair that makes
    /// the claim non-trivial is (inline keys present) AND
    /// (`chrome-*` absent) on the SAME frame, plus the
    /// descendant containment, which a SECOND scaffold would also break:
    /// `expect(key('panel'), findsOneWidget)` fails on a nested pair
    /// exactly as `chrome-close:` presence would fail on the floating path.
    Future<void> expectInline(
      WidgetTester tester, {
      required String entryKey,
      required String bodyKey,
      required String titleGolden,
    }) async {
      await ToolsMenu.openAndTap(tester, entryKey);
      await settle(tester);

      expect(key(bodyKey), findsOneWidget,
          reason: 'the panel body mounted in the editor ($bodyKey)');
      expect(key('panel'), findsOneWidget,
          reason: 'the SHARED scaffold (`editor_panel.dart`) is what wraps it — '
              'exactly ONE, so the nested pair §15 `UIR4-F1` rules out is '
              'structurally impossible here');
      expect(key('panel-title'), findsOneWidget);
      expect(key('panel-body'), findsOneWidget);
      expect(key('panel-close'), findsOneWidget,
          reason: 'the scaffold offers the `panelClose` affordance, as it did '
              'before ui-r4b moved the scaffold to the presenter');
      expect(textOf(tester, 'panel-title'), titleGolden,
          reason: 'the title is the panel\'s own ARB resource, read through the '
              'SCAFFOLD-OWNED key, not a seam-specific one');
      expect(
          find
              .descendant(of: key('panel-body'), matching: key(bodyKey))
              .evaluate()
              .length,
          1,
          reason: 'the body sits in the scaffold\'s body slot');
      expect(key(surfaceKey(entryKey)), findsNothing,
          reason: '§2 path 3 adds NO floating surface');
      expect(key('chrome-title:$entryKey'), findsNothing);
      expect(key(closeKey(entryKey)), findsNothing,
          reason: 'and no second close affordance');
      expect(key('chrome-mount'), findsNothing,
          reason: 'no floating mount point at all on the inline path');
      expect(tester.takeException(), isNull);
    }

    testWidgets('R4B-INLINE-01 Export: the same scaffold, the same title, and no '
        '`chrome-*` key (acceptance 5)', (tester) async {
      stage(tester);
      final controller = await controllerFor();
      await pumpBare(
        tester,
        AisetEditor(
          controller: controller,
          exportSink: (_) async => const AisetSinkOutcome(success: true),
        ),
      );
      await expectInline(tester,
          entryKey: 'operations-export',
          bodyKey: 'export-panel',
          titleGolden: AisetEditorStrings.exportTitle);
    });

    testWidgets('R4B-INLINE-02 Import: the same scaffold, the same title, and no '
        '`chrome-*` key (acceptance 5)', (tester) async {
      stage(tester);
      final controller = await controllerFor();
      await pumpBare(
        tester,
        AisetEditor(
          controller: controller,
          importReader: () async =>
              AisetImportSourceResult(text: kSixLeafDocument),
        ),
      );
      await expectInline(tester,
          entryKey: 'operations-import',
          bodyKey: 'import-panel',
          titleGolden: AisetEditorStrings.importTitle);
    });

    testWidgets('R4B-INLINE-03 LKG: the same scaffold, the same title, and no '
        '`chrome-*` key (acceptance 5)', (tester) async {
      stage(tester);
      seamCalls = 0;
      final controller = await controllerFor();
      await pumpBare(tester, AisetEditor(controller: controller));
      await expectInline(tester,
          entryKey: 'operations-lkg',
          bodyKey: 'lkg-panel',
          titleGolden: AisetEditorStrings.lkgTitle);
      expect(key('lkg-loading'), findsNothing,
          reason: 'anti-vacuity: the inline body really settled, so the '
              'assertions above describe a live panel and not an empty slot');
      expect(seamCalls, 1,
          reason: 'and the inline path runs the live query exactly once');
    });

    testWidgets('R4B-INLINE-04 the inline `panel-close` still dismisses, and only '
        'the panel leaves (one dismissal hook for every path)', (tester) async {
      stage(tester);
      final controller = await controllerFor();
      await pumpBare(
        tester,
        AisetEditor(
          controller: controller,
          exportSink: (_) async => const AisetSinkOutcome(success: true),
        ),
      );
      await ToolsMenu.openAndTap(tester, 'operations-export');
      await settle(tester);
      expect(key('export-panel'), findsOneWidget,
          reason: 'precondition: the panel is open');

      await tester.ensureVisible(key('panel-close'));
      await tester.tap(key('panel-close'), warnIfMissed: false);
      await settle(tester);
      expect(key('export-panel'), findsNothing,
          reason: 'the scaffold close runs the owner\'s `_closeExport`');
      expect(key('panel'), findsNothing,
          reason: 'and the whole presentation leaves: a closed panel keeps no '
              'layout (§D0)');
      expect(key('toolbar-validate'), findsOneWidget,
          reason: 'anti-vacuity: the editor is still there — the close '
              'removed the panel, not the tree');
      expect(tester.takeException(), isNull);
    });
  });

  // -- §9 host-dialog path (acceptance 6) --------------------------------

  group('a Material host gets the host dialog for every panel', () {
    /// The three things acceptance 6 names, per panel.
    Future<void> expectFloating(
      WidgetTester tester,
      String entryKey,
      String bodyKey,
    ) async {
      await ToolsMenu.openAndTap(tester, entryKey);
      await settle(tester);
      expect(key(surfaceKey(entryKey)), findsOneWidget,
          reason: 'path 1: the panel IS a floating surface on the host route — '
              'this is exactly what the inline path must NOT show');
      expect(key(bodyKey), findsOneWidget,
          reason: 'the body is INSIDE that surface');
      expect(
          find.descendant(of: key(surfaceKey(entryKey)), matching: key(bodyKey)),
          findsOneWidget);
      expect(
          find.descendant(
              of: key(surfaceKey(entryKey)), matching: key('panel')),
          findsNothing,
          reason: 'and NOT wrapped in a second inline scaffold (the nested pair '
              '§15 `UIR4-F1` rules out)');
      expect(key('panel-title'), findsNothing,
          reason: 'the surface\'s title is the seam\'s own `chrome-title:` node: '
              'an assertion on `panel-title` can therefore never be '
              'satisfied by an inline box hiding offstage');
      expect(textOf(tester, 'chrome-title:$entryKey'), isNotEmpty,
          reason: 'the surface\'s title is the seam\'s own `chrome-title:` node: '
              'an assertion on `panel-title` can therefore never be '
              'satisfied by an inline box hiding offstage');
      expect(key(closeKey(entryKey)), findsOneWidget,
          reason: 'the surface offers its own close affordance');
      expect(tester.takeException(), isNull);
    }

    testWidgets('R4B-FLOAT-01 Export', (tester) async {
      stage(tester);
      final controller = await controllerFor();
      await pumpHost(
        tester,
        AisetEditor(
          controller: controller,
          exportSink: (_) async => const AisetSinkOutcome(success: true),
        ),
      );
      await expectFloating(tester, 'operations-export', 'export-panel');
    });

    testWidgets('R4B-FLOAT-02 Import', (tester) async {
      stage(tester);
      final controller = await controllerFor();
      await pumpHost(
        tester,
        AisetEditor(
          controller: controller,
          importReader: () async =>
              AisetImportSourceResult(text: kSixLeafDocument),
        ),
      );
      await expectFloating(tester, 'operations-import', 'import-panel');
    });

    testWidgets('R4B-FLOAT-03 LKG', (tester) async {
      stage(tester);
      final controller = await controllerFor();
      await pumpHost(tester, AisetEditor(controller: controller));
      await expectFloating(tester, 'operations-lkg', 'lkg-panel');
    });

    testWidgets('R4B-FLOAT-04 the keyboard stays inside the surface, a Show-details '
        'toggle inside it resets nothing, and its close affordance dismisses it',
        (tester) async {
      // This is the FLOATING counterpart of
      // `editor_ui4a_import_review_order_test.dart` UI4a-V3, whose host shape
      // ui-r4b had to correct (that file records the derivation). V3's subject
      // is "the panel coexists with the search field", i.e. §2 path 3;
      // on path 1 the same claim is "the panel is MODAL and its own
      // toggle is inert about review state", which is what this case pins
      // positively so the round asserts nothing less than before.
      stage(tester);
      final controller = await controllerFor(document: docWith('old'));
      await pumpHost(
        tester,
        AisetEditor(
          controller: controller,
          importReader: () async => AisetImportSourceResult(
              text: docWith('new'), displayName: 'incoming.json5'),
        ),
      );
      await controller.stageOperation(const AisetOperation(
          kind: AisetOperationKind.set, path: '/voice', valueText: '"drafted"'));
      await settle(tester);
      final stagedBefore = controller.stagedOperations.length;
      final epochBefore = controller.draftEpoch;

      await ToolsMenu.openAndTap(tester, 'operations-import');
      await settle(tester);
      expect(key(surfaceKey('operations-import')), findsOneWidget,
          reason: 'precondition: the review floats on the host route');
      expect(key('import-previewing'), findsNothing,
          reason: 'precondition: the dry-run preview settled');

      // THE WALL, asserted by focus-scope IDENTITY plus real traversal,
      // and measured from a STABLE keyboard position rather
      // than from the seam's autofocus. WHY that matters, and the
      // boundary this case records honestly (finding `UIR4B-F2`,
      // a `chrome_presentation.dart` lifecycle matter OUT of this
      // round's write scope): on the host path the surface autofocuses its
      // own close affordance while it mounts, and once the BODY settles
      // (here: the Import reader resolving, which makes the mount
      // refresh the route page) `FocusManager` reports the ROUTE scope as
      // primary instead — the probe showed
      // `chrome-close:operations-import` → `_ModalScopeState Focus Scope` with no
      // traversal in between. The wall itself is intact: a
      // `FocusScope` bounds traversal, so while the surface holds the
      // keyboard no walk can leave it (asserted below, and the
      // delivered KB-08 pins the same for a menu). What r4b
      // measures is that a real panel body reaches that wall. The
      // body's own controls are `Semantics` + `GestureDetector`
      // (the stage-4 panels predate the seam's `_AisetChromeAction`), so
      // the surface's single traversal stop is its close affordance —
      // which makes CONFINEMENT the assertion, not "N stops
      // cycle".
      final FocusScopeNode surface =
          FocusScope.of(tester.element(key('import-panel')));
      final FocusScopeNode toolbar =
          FocusScope.of(tester.element(key('toolbar-validate')));
      expect(identical(surface, toolbar), isFalse,
          reason: 'the surface owns a scope of its own — the r2b-c §20 wall, '
              'reached here through a REAL panel body rather than through the '
              'seam\'s own test scaffolding');

      // Start the walk from a control INSIDE the surface, so the
      // precondition is a fact about the tree and not about a
      // focus the seam may or may not still hold.
      final FocusNode inSurface =
          Focus.of(tester.element(key(closeKey('operations-import'))));
      inSurface.requestFocus();
      await settle(tester);
      expect(inSurface.hasFocus, isTrue,
          reason: 'precondition: the surface\'s own affordance is a real '
              'keyboard stop inside it');
      expect(
          identical(FocusManager.instance.primaryFocus!.enclosingScope, surface),
          isTrue,
          reason: 'the keyboard is INSIDE the surface\'s scope before the walk');

      // Walking the keyboard never leaves that scope.
      final visited = <String>[];
      for (int i = 0; i < 6; i++) {
        FocusManager.instance.primaryFocus!.nextFocus();
        await settle(tester);
        final FocusNode? primary = FocusManager.instance.primaryFocus;
        visited.add(primary!.debugLabel ?? '(null)');
        expect(identical(primary.enclosingScope, surface), isTrue,
            reason: 'every stop of the traversal is inside the open surface; a '
                'keyboard user must not be able to walk into the toolbar behind '
                'the barrier (visited: $visited)');
      }
      expect(toolbar.hasPrimaryFocus, isFalse,
          reason: 'explicitly: the primary-row command never took focus');

      // A body state change INSIDE the surface must not reset the
      // review, the draft, or the commit offer (residual risk (c)).
      await tester.ensureVisible(key('import-show-details-toggle'));
      await tester.tap(key('import-show-details-toggle'), warnIfMissed: false);
      await settle(tester);
      expect(key('import-candidate-body'), findsOneWidget,
          reason: 'the reveal works inside a floating surface');
      expect(key('import-previewing'), findsNothing,
          reason: 'and it starts no re-preview (§D1: the toggle is view state)');
      expect(controller.stagedOperations.length, stagedBefore);
      expect(controller.draftEpoch, epochBefore,
          reason: 'the editor draft is untouched by a panel toggle');

      // The surface's own close affordance runs the owner's
      // dismissal (`_closeImport`).
      await tester.tap(key(closeKey('operations-import')),
          warnIfMissed: false);
      await settle(tester);
      expect(key(surfaceKey('operations-import')), findsNothing,
          reason: 'the close affordance dismissed the host surface');
      expect(key('import-panel'), findsNothing,
          reason: 'and the body left with it: no document-derived copy outlives '
              'the panel (§D0)');
      expect(tester.takeException(), isNull);
    });

    testWidgets('R4B-FLOAT-05 a barrier dismissal also routes through the owner '
        '(one dismissal hook for every path)', (tester) async {
      stage(tester);
      final controller = await controllerFor();
      await pumpHost(
        tester,
        AisetEditor(
          controller: controller,
          exportSink: (_) async => const AisetSinkOutcome(success: true),
        ),
      );
      await ToolsMenu.openAndTap(tester, 'operations-export');
      await settle(tester);
      expect(key(surfaceKey('operations-export')), findsOneWidget,
          reason: 'precondition: the host surface is up');

      // Path 1 uses the ROUTE's own barrier (which the SDK
      // keys), so `ToolsMenu.dismiss` delivers the outside tap on the
      // barrier area above the surface.
      await ToolsMenu.dismiss(tester);
      expect(key(surfaceKey('operations-export')), findsNothing,
          reason: 'the barrier pop dismissed the surface');
      expect(key('export-panel'), findsNothing,
          reason: 'and the owner stopped asking: `_closeExport` ran from the '
              'route completion, not only from the button');
      expect(tester.takeException(), isNull);
    });
  });

  // -- residual risk (a): `initState` during a deferred mount (acceptance 7) ---

  group('a floating body initializes exactly once', () {
    testWidgets('R4B-ONCE-01 Import: the host reader is invoked ONCE across the '
        'one-frame deferred mount, and there is exactly one surface',
        (tester) async {
      stage(tester);
      final controller = await controllerFor();
      int readerCalls = 0;
      await pumpHost(
        tester,
        AisetEditor(
          controller: controller,
          importReader: () async {
            readerCalls++;
            // A REAL async gap: the hazard is the mount frame itself,
            // during which a route page that cached its content would rebuild
            // the body and re-run `initState`, reading the host TWICE.
            await Future<void>.delayed(Duration.zero);
            return AisetImportSourceResult(
                text: docWith('once'), displayName: 'once.json5');
          },
        ),
      );
      expect(readerCalls, 0, reason: 'precondition: closed means no read');

      await ToolsMenu.openAndTap(tester, 'operations-import');
      await settle(tester);

      expect(readerCalls, 1,
          reason: '§D1 "opening IS a fetch", and it happens ONCE: '
              '`ImportPanel.initState` invokes the reader DURING build, so a '
              'second `initState` on the deferred-mount frame is exactly the '
              'residual risk 3a of §15 `UIR4-F1`');
      expect(key('import-panel'), findsOneWidget);
      expect(key(surfaceKey('operations-import')), findsOneWidget,
          reason: 'exactly ONE surface: a torn-down-and-rebuilt mount would '
              'leave a second keyed box or a second reader call');
      expect(key('chrome-mount'), findsOneWidget,
          reason: 'and one zero-size mount point for it');
      expect(textOf(tester, 'import-source'),
          '${AisetEditorStrings.importSourceLabel}: once.json5',
          reason: 'the review settled from THAT one read');
      expect(tester.takeException(), isNull);

      // ANTI-VACUITY for the count itself: a reader that was
      // never called would also report `1` if the call were made once at
      // mount and never again. Closing and re-opening MUST
      // re-read, so the number above is a tally of real
      // `initState` runs and not a constant.
      await tester.tap(key(closeKey('operations-import')),
          warnIfMissed: false);
      await settle(tester);
      expect(key('import-panel'), findsNothing,
          reason: 'precondition: the review really closed');
      await ToolsMenu.openAndTap(tester, 'operations-import');
      await settle(tester);
      expect(readerCalls, 2,
          reason: 'the second open is a second `initState` and a second host '
              'read (§D1: opening IS a fetch) — which is what makes the `1` '
              'above a measured count rather than a stuck counter');
      expect(key(surfaceKey('operations-import')), findsOneWidget,
          reason: 'and still exactly one surface after the re-open');
      expect(tester.takeException(), isNull);
    });

    testWidgets('R4B-ONCE-02 LKG: the live `loadLkg` query runs once on the '
        'floating path, and a re-open re-runs it', (tester) async {
      stage(tester);
      final controller = await controllerFor();
      seamCalls = 0;
      await pumpHost(tester, AisetEditor(controller: controller));
      expect(seamCalls, 0, reason: 'precondition: closed means no query');

      await ToolsMenu.openAndTap(tester, 'operations-lkg');
      await settle(tester);
      expect(seamCalls, 1,
          reason: '§D4 "opening IS the command", once, across the deferred mount');
      expect(key('lkg-recovered'), findsOneWidget);

      await tester.tap(key(closeKey('operations-lkg')),
          warnIfMissed: false);
      await settle(tester);
      expect(key(surfaceKey('operations-lkg')), findsNothing);
      await ToolsMenu.openAndTap(tester, 'operations-lkg');
      await settle(tester);
      expect(seamCalls, 2,
          reason: 'a re-open is a NEW live query (§D4: never a cached banner), '
              'so the count above is not a stale-mount coincidence');
      expect(tester.takeException(), isNull);
    });
  });

  // -- residual risk (b): the §D4 hand-off while a surface dismisses -----------

  group('the §D4 LKG → Import hand-off survives the presentation', () {
    testWidgets('R4B-HANDOFF-01 on the host path: LKG dismisses, Import opens, and '
        'the handed source — not the host seam — feeds the review',
        (tester) async {
      stage(tester);
      final controller = await controllerFor();
      seamCalls = 0;
      // The host seam IS wired, on purpose: proving the override
      // means proving the host reader did NOT run while a handed copy
      // was in hand (§D4: the override WINS over the host seam).
      int hostReaderCalls = 0;
      await pumpHost(
        tester,
        AisetEditor(
          controller: controller,
          importReader: () async {
            hostReaderCalls++;
            return AisetImportSourceResult(
                text: docWith('host-side'), displayName: 'host.json5');
          },
        ),
      );

      await ToolsMenu.openAndTap(tester, 'operations-lkg');
      await settle(tester);
      expect(key('lkg-use-as-import'), findsOneWidget,
          reason: 'precondition: a recovered copy this principal may read offers '
              '§D4\'s ONE acted affordance');
      expect(key(surfaceKey('operations-lkg')), findsOneWidget);

      await tester.ensureVisible(key('lkg-use-as-import'));
      await tester.tap(key('lkg-use-as-import'), warnIfMissed: false);
      await settle(tester);

      expect(key(surfaceKey('operations-lkg')), findsNothing,
          reason: 'the LKG surface left: `_lkgUseAsImportSource` clears '
              '`_lkgExpanded`, and the mount tears the presentation down with it');
      expect(key('lkg-panel'), findsNothing,
          reason: 'and its body is really gone, not hidden behind the review');
      expect(key('import-panel'), findsOneWidget,
          reason: 'the §D1 review opened off the SAME transition (§10: a '
              'recovered copy goes through Import review, never a one-tap restore)');
      expect(key(surfaceKey('operations-import')), findsOneWidget,
          reason: 'and it floats, exactly as the LKG panel did: the hand-off did '
              'not fall back onto a different §2 path');
      expect(hostReaderCalls, 0,
          reason: 'the HOST seam never ran, so the review below is provably about '
              'the handed LKG copy and not about a picker');
      expect(textOf(tester, 'import-source'),
          '${AisetEditorStrings.importSourceLabel}: last-known-good abcd1234',
          reason: 'the label names the handed source, and `abcd1234` is the '
              'bounded tail of THE token this seam answered with — identity, not '
              'merely "some source" (the same pairing UI5-04 pins)');
      expect(key('import-previewing'), findsNothing,
          reason: 'the synthetic one-shot reader served it and the dry run settled '
              '— exactly once (residual risk 3a for the handed reader)');
      await tester.ensureVisible(key('import-show-details-toggle'));
      await tester.tap(key('import-show-details-toggle'), warnIfMissed: false);
      await settle(tester);
      expect(candidateText(tester), contains('"$kLkgMarkerValue"'),
          reason: 'the merged candidate carries the recovered copy\'s distinctive '
              'value: the exact object reached the review, so a stale '
              '`_lkgImportSource` is impossible');
      expect(candidateText(tester), isNot(contains('host-side')),
          reason: 'and NOT the host reader\'s text');
      expect(tester.takeException(), isNull);
    });

    testWidgets('R4B-HANDOFF-02 the same hand-off inline (bare host) still works — '
        'the refactor did not make §D4 path-dependent', (tester) async {
      stage(tester);
      final controller = await controllerFor();
      seamCalls = 0;
      await pumpBare(tester, AisetEditor(controller: controller));
      await ToolsMenu.openAndTap(tester, 'operations-lkg');
      await settle(tester);
      expect(textOf(tester, 'panel-title'), AisetEditorStrings.lkgTitle,
          reason: 'precondition: inline LKG, so `panel-title` is the title read');
      expect(key('lkg-use-as-import'), findsOneWidget);

      await tester.ensureVisible(key('lkg-use-as-import'));
      await tester.tap(key('lkg-use-as-import'), warnIfMissed: false);
      await settle(tester);
      expect(key('lkg-panel'), findsNothing);
      expect(key('import-panel'), findsOneWidget);
      expect(key('chrome-panel:operations-import'), findsNothing,
          reason: 'and the review is INLINE too: a hand-off must not silently '
              'switch a bare host onto a floating path');
      expect(textOf(tester, 'panel-title'), AisetEditorStrings.importTitle,
          reason: 'the one scaffold in the tree re-titled itself from the '
              'presenter\'s arguments');
      expect(key('panel'), findsOneWidget,
          reason: 'still EXACTLY ONE scaffold across the hand-off');
      expect(tester.takeException(), isNull);
    });
  });

  // -- residual risk (c): a phase change must reach the mounted surface --------

  group('a body phase transition settles INSIDE the floating surface', () {
    testWidgets('R4B-PHASE-01 LKG `loading → done`: the revision row appears '
        'within the SAME surface, with no second route and no stale skeleton',
        (tester) async {
      stage(tester);
      final controller = await controllerFor();
      seamCalls = 0;
      // Hold the seam open, so the panel MUST mount in `_LkgPhase.loading`.
      final gate = Completer<AisetStoredDocument>();
      seamGate = gate;
      await pumpHost(tester, AisetEditor(controller: controller));

      await ToolsMenu.openAndTap(tester, 'operations-lkg');
      await settle(tester);
      expect(key(surfaceKey('operations-lkg')), findsOneWidget,
          reason: 'precondition: the surface is mounted');
      expect(key('lkg-loading'), findsOneWidget,
          reason: 'precondition: the body is STILL loading — this is the stale '
              'skeleton the assertion below must move past');
      expect(key('lkg-revision'), findsNothing);

      gate.complete(const AisetStoredDocument(
          sourceText: kLkgDoc, revision: kLkgToken, loadedFrom: 'lkg'));
      await settle(tester);
      seamGate = null;

      expect(key('lkg-loading'), findsNothing,
          reason: 'R2A-L3: the route page binds a CLOSURE to the mount state, '
              'so a `setState` in the body reaches the surface content instead of '
              'showing the mount-time skeleton');
      expect(textOf(tester, 'lkg-revision'),
          '${AisetEditorStrings.lkgRevisionLabel}: $kLkgToken',
          reason: 'the settled content is the real thing, verbatim');
      expect(key('lkg-recovered'), findsOneWidget);
      expect(key(surfaceKey('operations-lkg')), findsOneWidget,
          reason: 'IN PLACE: still exactly one surface — a phase change that '
              're-pushed the route would show two, or leave the old one');
      expect(seamCalls, 1,
          reason: 'and the settle came from the ONE query, not a re-issue');
      expect(tester.takeException(), isNull);
    });

    testWidgets('R4B-PHASE-02 Export: a `busy → outcome` transition in the body '
        'reaches the floating surface too (the same rule, second panel)',
        (tester) async {
      stage(tester);
      final controller = await controllerFor();
      final gate = Completer<AisetSinkOutcome>();
      await pumpHost(
        tester,
        AisetEditor(
          controller: controller,
          exportSink: (_) async => gate.future,
        ),
      );
      await ToolsMenu.openAndTap(tester, 'operations-export');
      await settle(tester);
      expect(key(surfaceKey('operations-export')), findsOneWidget,
          reason: 'precondition: the surface is mounted');
      expect(key('export-outcome'), findsNothing,
          reason: 'precondition: nothing has settled yet');

      await tester.ensureVisible(key('export-confirm-button'));
      await tester.tap(key('export-confirm-button'), warnIfMissed: false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      expect(key('export-busy'), findsOneWidget,
          reason: 'precondition: the command is in flight inside the surface');

      gate.complete(const AisetSinkOutcome(success: true));
      await settle(tester);
      expect(key('export-busy'), findsNothing);
      expect(key('export-outcome'), findsOneWidget,
          reason: 'the body\'s own async state change reached the mounted '
              'surface (the closure-binding rule of R4B-PHASE-01, on a second '
              'panel)');
      expect(textUnder(tester, 'export-outcome'), AisetEditorStrings.exportDone,
          reason: 'the terminal answer paints inside the floating surface');
      expect(key(surfaceKey('operations-export')), findsOneWidget,
          reason: 'still exactly one surface');
      expect(tester.takeException(), isNull);
    });
  });

  // -- §40 coverage of the seam's own close affordance (acceptance 10) ---------

  group('the seam close affordance carries §40 help on a floating surface', () {
    for (final String entryKey in <String>[
      'operations-export',
      'operations-import',
      'operations-lkg',
    ]) {
      testWidgets('R4B-TIP-01 $entryKey: hovering `chrome-close:<keyName>` '
          'publishes and shows the `panelClose` resource', (tester) async {
        stage(tester);
        final SemanticsHandle handle = tester.ensureSemantics();
        final controller = await controllerFor();
        await pumpHost(
          tester,
          AisetEditor(
            controller: controller,
            exportSink: (_) async => const AisetSinkOutcome(success: true),
            importReader: () async =>
                AisetImportSourceResult(text: kSixLeafDocument),
          ),
        );
        await ToolsMenu.openAndTap(tester, entryKey);
        await settle(tester);
        final String close = closeKey(entryKey);
        expect(key(close), findsOneWidget,
            reason: 'precondition: the surface owns the close affordance');

        // The published accessible name first: §40's rule is that
        // the bubble and the announced hint are the SAME resource.
        final Semantics node = tester.widget<Semantics>(key(close));
        expect(node.properties.label, AisetEditorStrings.panelClose,
            reason: 'the chrome action publishes its label as its hint '
                '(`_AisetChromeAction` uses `hint ?? label`, and the close '
                'affordance is built with `label: chromeOf(context).panelClose` '
                'and no `hint` of its own)');

        final TestGesture g =
            await tester.createGesture(kind: PointerDeviceKind.mouse);
        await g.addPointer(location: const Offset(2, 2));
        await tester.pump();
        await g.moveTo(tester.getCenter(key(close)));
        await tester.pump();
        expect(key('chrome-tip'), findsNothing,
            reason: 'the dwell is real — an instant bubble on the first pixel of '
                'hover is not the documented behavior');
        await tester.pump(const Duration(milliseconds: 300));
        expect(key('chrome-tip'), findsOneWidget,
            reason: '§40: the affordance has a help surface');
        expect(
            tester
                .widget<Text>(find.descendant(
                    of: key('chrome-tip'), matching: find.byType(Text)))
                .data,
            AisetEditorStrings.panelClose,
            reason: 'identity: the bubble text IS what the node publishes');
        await g.removePointer();
        await tester.pump();
        expect(tester.takeException(), isNull);
        // `ensureSemantics` must be disposed INLINE: the framework runs
        // its verification before `addTearDown`.
        handle.dispose();
      });
    }
  });
}

  /// An [AisetMemoryStorage] wrapper that DECLARES a last-known-good chain
/// (see `controllerFor` for why this is required rather than
/// decorative). Only the three members of `AisetStorage`
/// are delegated; §D4's query goes through the registration's
/// `lastKnownGood` seam, not through the adapter.
final class _LkgStorage implements AisetStorage {
  _LkgStorage(this.inner);

  final AisetMemoryStorage inner;

  @override
  AisetStorageCapabilities get capabilities => AisetStorageCapabilities(
        mode: StorageMode.memory,
        persistent: false,
        conditionalWrite: true,
        crossContextConcurrency: false,
        sourcePreservation: true,
        backup: true,
        history: false,
        loadLkg: true,
        changeNotifications: false,
        validationAuthority: ValidationAuthority.none,
        note: 'test wrapper: the LKG seam is wired; the wrapper keeps no slots',
      );

  @override
  Future<AisetStoredDocument> read() => inner.read();

  @override
  Future<AisetCommitResult> compareAndSwap({
    required String expectedRevision,
    required String sourceText,
  }) =>
      inner.compareAndSwap(
          expectedRevision: expectedRevision, sourceText: sourceText);

  @override
  Future<AisetCommitResult> createIfAbsent(String sourceText) =>
      inner.createIfAbsent(sourceText);
}
