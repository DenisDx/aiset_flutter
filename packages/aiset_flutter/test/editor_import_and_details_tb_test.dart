import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:aiset_flutter/src/widgets/aiset_host_basics.dart'
    show ensureHostBasics;
import 'package:aiset_flutter/src/widgets/import_panel.dart';
import 'package:aiset_flutter/src/widgets/theme_resolve.dart' show AisetPaint;
import 'package:flutter/material.dart' show ColorScheme, TextScaler, Theme, ThemeData;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_utils/l10n_goldens.dart';
import 'test_utils/render_fixtures.dart';

// Two adversarial clusters the shipped row-2b / row-3b suites
// do not probe:
//
//  TB-T5  the technical-details toggle at the 360px
//         COMPACT width: its long label + the long
//         `hintTechnicalDetails` sentence on one line is a
//         RenderFlex risk; and the OPEN state must not
//         push a ROW's technical line outside the capped form
//         (the row-2a cap and the row-2b disclosure
//         meet here and neither suite tests the joint).
//
//  TB-T7  the Import review panel's default-collapsed
//         raw JSON and the Show-details toggle across the
//         whole review lifecycle: (a) the candidate must be
//         ABSENT BEFORE the first toggle tap — the
//         reviewer explicitly flagged that a test could
//         read `import-candidate-body` before the V2-style
//         flip and V1 only measures the paint
//         ORDER, so this is a genuine coverage seam; (b) the
//         merge indicator must stay readable at 2× text scale in a
//         360px panel — row 3's
//         "distinguish the sample import from a replacement"
//         clause; (c) the shipped Show-details default on a
//         FRESH panel after a commit + reopen.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const double kCompactWidth = 360;

  Finder key(String keyName) =>
      find.byKey(ValueKey<String>(keyName), skipOffstage: false);

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
    }
  }

  Future<AisetEditorController> openRender(WidgetTester tester,
      {double width = 1200, double height = 8000, TextScaler? scaler}) async {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = await openRenderController();
    await tester.pumpWidget(ensureHostBasics(
      MediaQuery(
        data: MediaQueryData(textScaler: scaler ?? TextScaler.noScaling),
        child: AisetEditor(controller: controller),
      ),
    ));
    await tester.pump();
    await settle(tester);
    return controller;
  }

  group('TB-T5 the technical-details toggle at the 360 compact width',
      () {
    testWidgets('the long hint sentence below the toggle wraps and does '
        'NOT overflow the row (proposal_1 119-121 "stack within a '
        'section instead of shrinking the controls")', (tester) async {
      await openRender(tester, width: kCompactWidth);

      expect(key('details-technical-toggle'), findsOneWidget);
      expect(key('details-technical-hint'), findsOneWidget,
          reason: 'the same sentence shown VISIBLE under the control '
              '(aiset_editor.dart:2311) must be present at 360 too');

      // The toggle label must be the real chrome text
      // and be tappable.
      expect(
          tester
              .widget<Text>(find.descendant(
                  of: key('details-technical-toggle-label'),
                  matching: find.byType(Text)))
              .data,
          AisetEditorStrings.detailsTechnicalShow);
      expect(tester.takeException(), isNull,
          reason: 'a RenderFlex overflow at 360 with the long '
              'hint sentence is exactly the failure this probe '
              'exists for');

      // Tapping must open the details.
      await tester.tap(key('details-technical-toggle'), warnIfMissed: false);
      await settle(tester);
      expect(key('row-key:/ui/volume'), findsOneWidget,
          reason: 'the disclosure opens at 360 too');
      expect(tester.takeException(), isNull);
    });

    testWidgets('at 2× text scale the toggle hint and label are '
        'readable, still zero overflow (row 2 "verify in '
        'light/dark and at increased text scale")', (tester) async {
      await openRender(tester,
          width: kCompactWidth, scaler: const TextScaler.linear(2.0));
      expect(key('details-technical-toggle'), findsOneWidget);
      expect(tester.takeException(), isNull,
          reason: 'no overflow at 2x scale either');
      await tester.tap(key('details-technical-toggle'), warnIfMissed: false);
      await settle(tester);
      expect(key('row-key:/ui/volume'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a host theme that OVERRIDES accent changes '
        'the disclosure focus ring color (the '
        '"paint.accent" doc claim, probed through a host scheme)',
        (tester) async {
      const hostPrimary = Color(0xFFFF8000);
      const hostOnSurface = Color(0xFF123456);
      final scheme = ColorScheme.light(
        primary: hostPrimary,
        onSurface: hostOnSurface,
      );

      tester.view.physicalSize = const Size(1280, 8000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final controller = await openRenderController();
      await tester.pumpWidget(Theme(
        data: ThemeData(colorScheme: scheme),
        child: ensureHostBasics(AisetEditor(controller: controller)),
      ));
      await tester.pump();
      await settle(tester);

      final paint = AisetPaint.of(tester.element(key('aiset-editor-tree')));
      expect(paint.accent, hostPrimary,
          reason: 'the accent resolves to the host primary, '
              'NOT to a hard-coded literal');

      // The technical-details toggle uses _TapArea, which
      // paints the ring.
      final node = Focus.of(tester.element(key('details-technical-toggle')));
      node.requestFocus();
      await settle(tester);
      final ring = find
          .descendant(of: key('details-technical-toggle'), matching: find.byType(DecoratedBox))
          .evaluate()
          .map((e) => (e.widget as DecoratedBox).decoration)
          .cast<BoxDecoration>()
          .where((d) => (d.border as Border?)?.top.width == 2.0)
          .toList();
      expect(ring, hasLength(1),
          reason: 'exactly one ring under the toggle');
      expect(ring.single.border!.top.color, hostPrimary,
          reason: 'the ring is the host accent, not the shipped '
              'literal — non-vacuity: a hardcoded color '
              'would keep painting the shipped one');
    });
  });

  group('TB-T7 the Import review raw JSON is hidden by DEFAULT (V1 '
      'measures only the paint ORDER)', () {
    /// The fixture document + a value for the
    /// declared-but-absent `extra`. Same shape as the
    /// shipped order test.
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

    Future<void> openImport(
      WidgetTester tester,
      AisetEditorController controller, {
      required String text,
      String? displayName = 'incoming.json5',
    }) async {
      tester.view.physicalSize = const Size(1200, 8000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      final panel = ensureHostBasics(ImportPanel(
        controller: controller,
        reader: () async =>
            AisetImportSourceResult(text: text, displayName: displayName),
        onClose: () {},
      ));
      await tester.pumpWidget(panel);
      await tester.pump();
      await settle(tester);
      expect(key('import-panel'), findsOneWidget,
          reason: 'precondition: the review body is rendered');
      expect(key('import-previewing'), findsNothing,
          reason: 'precondition: the dry-run preview has settled');
    }

    testWidgets('BEFORE any toggle tap, `import-candidate-body` and its '
        'title are NOT in the tree (row 3: raw JSON '
        'under Show details, i.e. collapsed by DEFAULT)',
        (tester) async {
      final controller = await controllerFor(docWith('hello'));
      await openImport(tester, controller, text: docWith('new'));

      // THE DEFAULT-COLLAPSED ASSERTION, phrased as
      // the reviewer asked (a test that reads the
      // candidate BEFORE flipping V2 must not
      // find it). The shipped V1 only measures the
      // paint ORDER and would pass even if the
      // candidate were visible by default but
      // painted LAST.
      expect(key('import-candidate-body'), findsNothing,
          reason: 'row 3 "raw JSON under Show details" means '
              'COLLAPSED by default; V1 does not pin this');
      expect(key('import-candidate-title'), findsNothing);
      expect(key('import-candidate-hidden'), findsNothing,
          reason: 'the WITHHELD line is also a candidate-state line and '
              'renders only once the section is expanded');

      // The toggle itself is present and says "Show".
      expect(key('import-show-details-toggle'), findsOneWidget);
      expect(
          tester
              .widget<Text>(find.descendant(
                  of: key('import-show-details-toggle'), matching: find.byType(Text)))
              .data,
          AisetEditorStrings.importShowDetails);

      // The MERGE INDICATOR is present from the first paint
      // (row 3 "distinguish the sample import from a replacement").
      expect(key('import-action-merge'), findsOneWidget);
      expect(tester.widget<Text>(key('import-action-merge')).data,
          AisetEditorStrings.importActionMerge,
          reason: 'the exact ARB wording, not a paraphrase');
      expect(key('import-merge-note'), findsOneWidget,
          reason: 'the fixed scope sentence beside the action line');

      // The active policy RECAP stays visible without
      // the disclosure (row 3's last clause).
      expect(key('import-confirm'), findsOneWidget);
      expect(key('import-flag-arrayMode'), findsOneWidget);
      expect(key('import-flag-preserve'), findsOneWidget);

      // NOW the flip reveals it.
      await tester.tap(key('import-show-details-toggle'), warnIfMissed: false);
      await settle(tester);
      expect(key('import-candidate-body'), findsOneWidget);
      expect(key('import-candidate-title'), findsOneWidget);
      expect(
          tester
              .widget<Text>(find.descendant(
                  of: key('import-show-details-toggle'), matching: find.byType(Text)))
              .data,
          AisetEditorStrings.importHideDetails);
    });

    testWidgets('a FRESH panel after a commit + reopen starts with '
        '`_showDetails = false` (the toggle state is per-mount view '
        'state, NOT persisted across the review lifecycle)',
        (tester) async {
      final controller = await controllerFor(docWith('hello'));
      await openImport(tester, controller, text: docWith('new'));
      // Open the details on the FIRST review.
      await tester.tap(key('import-show-details-toggle'), warnIfMissed: false);
      await settle(tester);
      expect(key('import-candidate-body'), findsOneWidget,
          reason: 'precondition: the details are open');

      // Commit (the same review), reaching `import-done`.
      expect(key('import-commit-button'), findsOneWidget);
      await tester.tap(key('import-commit-button'), warnIfMissed: false);
      await settle(tester);
      expect(key('import-done'), findsOneWidget,
          reason: 'the commit landed and the outcome body replaced the review');
      // The outcome body has no candidate and no toggle at all.
      expect(key('import-candidate-body'), findsNothing,
          reason: 'the review body is gone with the phase, so the toggle is '
              'gone too');
      expect(key('import-show-details-toggle'), findsNothing);

      // NOW re-open the panel over the SAME
      // controller (idempotent fresh mount per UI4A-F3).
      await openImport(tester, controller, text: docWith('again'));
      expect(key('import-show-details-toggle'), findsOneWidget);
      expect(key('import-candidate-body'), findsNothing,
          reason: 'a fresh ImportPanel State resets _showDetails to false; '
              'the shipped V2 comment "the REVEALED state survives '
              'a later review cycle" refers to a FLAG CHANGE inside one '
              'mounted panel (the `_flagChanged` path), not to the '
              'panel being reopened');
      expect(
          tester
              .widget<Text>(find.descendant(
                  of: key('import-show-details-toggle'), matching: find.byType(Text)))
              .data,
          AisetEditorStrings.importShowDetails);
    });

    testWidgets('the Show-details toggle resets NEITHER the merge flags '
        'nor the active-policy recap the reviewer '
        'must read before committing (row 3)',
        (tester) async {
      final controller = await controllerFor(docWith('hello'));
      await openImport(tester, controller, text: docWith('new'));

      // Change one merge flag to a non-default value.
      final replaceChip = key('import-flag-chip-arrayMode-replace');
      expect(replaceChip, findsOneWidget,
          reason: 'fixture: the `replace` chip of arrayMode is present');
      await tester.tap(replaceChip, warnIfMissed: false);
      await settle(tester);

      // The recap sentence right above the commit
      // must now name `replace`, not the default.
      String confirmText() => tester
          .widget<Text>(find.descendant(
              of: key('import-confirm'), matching: find.byType(Text)))
          .data!;
      final confirmLabel = confirmText();
      expect(confirmLabel, contains('replace'),
          reason: 'the reviewer reads the ACTIVE array policy '
              'from the confirmation, not from the chip row');

      await tester.tap(key('import-show-details-toggle'), warnIfMissed: false);
      await settle(tester);

      // The recap and the chip row are UNCHANGED by the toggle.
      expect(confirmText(), confirmLabel,
          reason: "row 3's \u0022before committing, a reviewer must still "
              'see the active array/secret policy\u0022 must survive opening '
              'the details — a toggle that re-derives or reloads the review '
              'would silently downgrade the flag and the confirmation text '
              'with it');
      expect(key('import-flag-arrayMode'), findsOneWidget,
          reason: 'the flag group itself is still mounted after the toggle');
      expect(key('import-flag-chip-arrayMode-replace'), findsOneWidget);

      // The candidate body is now visible.
      expect(key('import-candidate-body'), findsOneWidget);
    });
  });
}
