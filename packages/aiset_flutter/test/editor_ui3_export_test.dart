import 'dart:async';

import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:aiset_flutter/src/widgets/aiset_host_basics.dart'
    show ensureHostBasics;
import 'package:aiset_flutter/src/widgets/export_panel.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_utils/l10n_goldens.dart';
import 'test_utils/render_fixtures.dart';
import 'test_utils/tools_menu.dart';

// Stage-4 slice UI-3 (`proposal_stage4_service_operations.md` §D2,
// `SPEC.md` amendment 12 + `SPEC_.md` amendment 45): the Export panel
// and its `AisetExportSink` host seam.
//
// HOW THE PANEL IS REACHED HERE. UI-3's write scope is exactly two
// files: `lib/src/widgets/export_panel.dart` and this test. The
// `operations-export` overflow entry lives in `editor_toolbar.dart`,
// which UI-3 must not touch, and it is still `onTap: null` (§D0:
// "no seam means a disabled command, never a fake" — the example/showcase
// of slice 4g is what wires a real sink and flips that entry live). So
// these tests pump the `ExportPanel` widget itself — the
// actual UI-3 deliverable — under `ensureHostBasics`, the package's
// own production bare-tree scaffold (the amendment-16 minimum: a
// `Directionality`, a `MediaQuery`, the conditional fallback theme and
// the chrome `Localizations` scope, with NO `MaterialApp`). That is
// the same contract UI-1 pins for the overflow
// ("pinned by test to render under a BARE tree"), and it drives every
// §D2 control through its real keys.
//
// Conventions copied from the UI-2a/UI-2b suites: chrome asserted
// through the `AisetEditorStrings` goldens, the 6-pump `settle` drain,
// the amendment-14 public `register -> load -> controller` fixture, and
// the `Semantics`-key enablement read.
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

  /// The painted `Text` directly under [keyName] (the UI-2b
  /// `textUnder` shape — a `_FlatButton`-style control keeps exactly one
  /// `Text` inside its `Semantics`).
  String textUnder(WidgetTester tester, String keyName) => tester
      .widget<Text>(
          find.descendant(of: key(keyName), matching: find.byType(Text)))
      .data!;

  String textOf(WidgetTester tester, String keyName) =>
      tester.widget<Text>(key(keyName)).data!;

  bool? semanticsEnabled(WidgetTester tester, String keyName) =>
      tester.widget<Semantics>(key(keyName)).properties.enabled;

  /// The real service over a memory store seeded with
  /// [document], plus the controller the panel exports through. The
  /// [actor] is the principal the controller ACTS as; the starting
  /// snapshot is loaded as the demo principal exactly like the UI-2b
  /// harness does (§D0: the service re-checks the actor
  /// on every call, so the snapshot's provenance is not a
  /// permission).
  Future<AisetEditorController> controller(
    WidgetTester tester, {
    String document = kSixLeafDocument,
    Principal? actor,
  }) async {
    final service = AisetService()
      ..register(AisetDocumentRegistration(
        documentId: 'cfg',
        storage: AisetMemoryStorage(initialText: document),
        descriptorSource: kRenderDescriptor,
      ));
    return AisetEditorController(
      service: service,
      documentId: 'cfg',
      principal: actor ?? Principal.demo(),
      snapshot: await service.load('cfg', principal: Principal.demo()),
    );
  }

  /// The test scaffold: the panel under the package's own
  /// production host-basics injection (Directionality + MediaQuery +
  /// conditional theme + the chrome `Localizations` scope), with no
  /// `MaterialApp` anywhere (amendment 16).
  Future<void> pumpPanel(
    WidgetTester tester,
    Widget panel, {
    Size stage = const Size(1200, 8000),
  }) async {
    tester.view.physicalSize = stage;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(panel);
    await tester.pump();
  }

  /// The presentation `ui-r4b` gives the body.
  ///
  /// DERIVATION (`proposal_ui_update1.md` §9/§10, ruling `UIR4-F1`): §9 says
  /// the Export panel is PRESENTED through the §2 seam, so `ExportPanel` is
  /// now the BODY and the scaffold (title, bounded scroll, `panelClose`
  /// affordance) belongs to the presenter. The seam's INLINE path
  /// (`chrome_presentation.dart:903`) is literally
  /// `AisetEditorPanel(titleText, hintText, body, onClose)` with the SAME
  /// arguments the panel used to pass itself, so a direct-pump suite is the
  /// presenter and this is that same call: every `panel-title`
  /// and `panel-close` assertion below is unchanged in what it proves.
  Widget present(Widget body, {required VoidCallback onClose}) =>
      AisetEditorPanel(
        titleText: AisetEditorStrings.exportTitle,
        visible: true,
        body: body,
        onClose: onClose,
      );

  /// The §D2 panel, pumped open.
  Future<void> openExport(
    WidgetTester tester,
    AisetEditorController ctrl, {
    required AisetExportSink sink,
  }) async {
    await pumpPanel(
      tester,
      ensureHostBasics(
        present(
          ExportPanel(controller: ctrl, sink: sink),
          onClose: () {},
        ),
      ),
    );
    await settle(tester);
    expect(key('export-panel'), findsOneWidget,
        reason: 'precondition: the Export panel body is rendered');
  }

  group('the Export panel (UI-3 §D2)', () {
    testWidgets('UI3-01: the open panel renders its chrome strings and the '
        'array caveat, shows NO saved-version note on a clean draft, '
        'offers an ENABLED Export button, and enforces the separate '
        'ON-direction confirm (§D2 items 1/3/4/5; '
        '§D0: exportSecrets is OFF by default, so the safe '
        'direction needs no confirm)', (tester) async {
      final ctrl = await controller(tester);
      expect(ctrl.stagedOperations, isEmpty,
          reason: 'fixture: a clean draft');
      var closed = 0;
      await pumpPanel(
        tester,
        ensureHostBasics(present(
          ExportPanel(
              controller: ctrl,
              sink: (_) async => const AisetSinkOutcome(success: true)),
          onClose: () => closed++,
        )),
      );
      await settle(tester);

      // The title and the close affordance are the SHARED scaffold's
      // (§D0: "the four panels render their bodies through this
      // widget", so UI-1's `AisetEditorPanel` owns the title row, the
      // `panelClose` label, the bounded scroll and the paint —
      // exactly like the Doctor panel).
      expect(textOf(tester, 'panel-title'), AisetEditorStrings.exportTitle,
          reason: 'the panel title is the `exportTitle` chrome '
              'string, rendered through the shared scaffold');
      expect(textUnder(tester, 'panel-close'),
          AisetEditorStrings.panelClose,
          reason: 'the scaffold offers the `panelClose` affordance');

      // The §D2 body chrome: the toggle label and the always-present
      // array caveat (§D2 item 5, amendment 45's "surfaced in the export UI
      // warning text" obligation), and the command label.
      expect(textOf(tester, 'export-array-note'),
          AisetEditorStrings.exportArraySecretNote,
          reason: 'the array caveat is ALWAYS shown, as a plain visible '
              'Text line (§D2 item 5)');
      expect(textOf(tester, 'export-secrets-label'),
          AisetEditorStrings.exportSecretsLabel,
          reason: 'the secrets toggle row is labelled');
      expect(textUnder(tester, 'export-confirm-button'),
          AisetEditorStrings.exportConfirmButton,
          reason: 'the Export command carries the '
              '`exportConfirmButton` chrome string');

      // §D2 scope: export always writes the SAVED version, so the
      // saved-version note is the panel's DRAFT warning and belongs only
      // to a dirty editor.
      expect(key('export-saved-version-note'), findsNothing,
          reason: 'a clean draft shows no saved-version note');
      // §D2 item 1: OFF by default, so the confirm row is absent too.
      expect(key('export-secret-confirm'), findsNothing,
          reason: 'the ON-direction confirm renders only when the toggle '
              'is ON (§D2 item 3)');
      // §D2 item 2: this principal holds BOTH secret-export
      // permissions, so no disabled-hint is painted.
      expect(key('export-secrets-disabled-hint'), findsNothing,
          reason: 'a permitted actor sees no missing-permission hint');

      // The command is enabled for a fully-permitted actor with
      // the safe direction selected.
      expect(semanticsEnabled(tester, 'export-confirm-button'), isTrue,
          reason: 'exportSecrets OFF + readSource held ⇒ the command '
              'is enabled (§D2 item 1)');
      // Nothing has run yet: no outcome line.
      expect(key('export-outcome'), findsNothing,
          reason: 'no outcome renders before the first command');
      expect(closed, 0, reason: 'rendering alone never fires the close');

      // §D2 item 3: the ON direction is a separate, mandatory
      // confirmation. This principal holds BOTH
      // `settings_export_secret` and `settings_read_secret`, so the
      // toggle is enabled here (UI3-03 pins the other half).
      expect(semanticsEnabled(tester, 'export-secrets-toggle'), isTrue,
          reason: 'a fully-permitted actor may select the ON direction');
      await tester.tap(key('export-secrets-toggle'), warnIfMissed: false);
      await settle(tester);

      // The confirm row appears with its own chrome text, and
      // the command DROPS BACK to disabled until the tick
      // lands (§D2 item 3: "the Export button stays
      // disabled until this is checked").
      expect(textOf(tester, 'export-secret-confirm-label'),
          AisetEditorStrings.exportSecretConfirmCheck,
          reason: 'the ON direction shows its risk statement');
      expect(semanticsEnabled(tester, 'export-confirm-button'), isFalse,
          reason: 'the unsafe direction is NOT one-tap reachable: '
              'the separate confirm must be ticked first (§D2 item 3, '
              'amendment 12\'s separate secret policy)');
      expect(semanticsEnabled(tester, 'export-secret-confirm'), isTrue,
          reason: 'the confirm itself is the enabled control');

      // Ticking the confirm is what re-enables the command.
      await tester.tap(key('export-secret-confirm'), warnIfMissed: false);
      await settle(tester);
      expect(semanticsEnabled(tester, 'export-confirm-button'), isTrue,
          reason: 'ON + confirmed ⇒ the command is offered again');

      // Turning the direction back OFF drops the spent tick and the
      // confirm row, and the safe command is enabled with
      // no confirm at all (§D2 item 3: "the safe OFF direction
      // needs no extra confirm beyond the Export button itself").
      await tester.tap(key('export-secrets-toggle'), warnIfMissed: false);
      await settle(tester);
      expect(key('export-secret-confirm'), findsNothing,
          reason: 'the confirm row belongs only to the ON direction');
      expect(semanticsEnabled(tester, 'export-confirm-button'), isTrue,
          reason: 'back to the safe direction: enabled with no confirm');
      // Re-arming the ON direction requires a FRESH tick:
      // the spent confirmation is not remembered.
      await tester.tap(key('export-secrets-toggle'), warnIfMissed: false);
      await settle(tester);
      expect(semanticsEnabled(tester, 'export-confirm-button'), isFalse,
          reason: 'the confirm does not survive an OFF/ON round trip');
      expect(tester.takeException(), isNull);
    });

    testWidgets('UI3-02: with a pending draft the panel paints the '
        '`exportSavedVersionNote` — export writes the SAVED version and '
        'the unsaved draft is NOT in the copy (§D2 scope; the candidate '
        'export is deferred and this panel never exports it)',
        (tester) async {
      final ctrl = await controller(tester);
      // The same staging path UI-1's overflow test and the S4f
      // barrier use: the controller's own public draft command.
      await ctrl.stageOperation(const AisetOperation(
        kind: AisetOperationKind.set,
        path: '/ui/volume',
        valueText: '7',
      ));
      expect(ctrl.stagedOperations, isNotEmpty,
          reason: 'fixture: the draft is non-empty');
      expect(ctrl.lastValidation, isNull,
          reason: 'staging clears any remembered validation, so there is '
              'no candidate the panel COULD be tempted to export');

      await pumpPanel(
        tester,
        ensureHostBasics(present(
          ExportPanel(
              controller: ctrl,
              sink: (_) async => const AisetSinkOutcome(success: true)),
          onClose: () {},
        )),
      );
      await settle(tester);

      expect(textOf(tester, 'export-saved-version-note'),
          AisetEditorStrings.exportSavedVersionNote,
          reason: 'the draft note renders only when '
              'controller.stagedOperations is non-empty (§D2)');
      expect(semanticsEnabled(tester, 'export-confirm-button'), isTrue,
          reason: 'a pending draft does NOT disable the export — it '
              'exports the saved version, and says so');
      expect(tester.takeException(), isNull);
    });

    testWidgets('UI3-03: an actor that holds neither `exportSecret` '
        'nor `readSecret` sees the secrets toggle DISABLED with the '
        '`exportSecretsDisabledHint` as a VISIBLE Text line (not a '
        'tooltip), while the saved-direction command stays enabled '
        '(§D2 item 2; §D0: a disabled control names what is missing)',
        (tester) async {
      final noSecretExport = Principal('no-secret-export', const {
        AisetPermission.readSource,
        AisetPermission.readEffective,
      });
      expect(noSecretExport.has(AisetPermission.readSource), isTrue,
          reason: 'precondition: the actor MAY export the safe copy');
      expect(noSecretExport.has(AisetPermission.exportSecret), isFalse,
          reason: 'precondition: no secret-export permission');
      expect(noSecretExport.has(AisetPermission.readSecret), isFalse,
          reason: 'precondition: no secret-read permission');

      final ctrl = await controller(tester, actor: noSecretExport);
      await pumpPanel(
        tester,
        ensureHostBasics(present(
          ExportPanel(
              controller: ctrl,
              sink: (_) async => const AisetSinkOutcome(success: true)),
          onClose: () {},
        )),
      );
      await settle(tester);

      // The hint is a plain visible `Text`, not a tooltip: a
      // tooltip needs an `Overlay`, and §D0 keeps the package
      // route- and overlay-free so the bare-tree contract holds.
      expect(key('export-secrets-disabled-hint'), findsOneWidget);
      expect(textOf(tester, 'export-secrets-disabled-hint'),
          AisetEditorStrings.exportSecretsDisabledHint,
          reason: 'the disabled toggle names exactly which permissions are '
              'missing (§D2 item 2)');
      expect(semanticsEnabled(tester, 'export-secrets-toggle'), isFalse,
          reason: 'the ON direction is not offered at all (§D2 item 2)');
      // A disabled toggle cannot be flipped into the ON
      // direction, so the confirm row never appears.
      await tester.tap(key('export-secrets-toggle'), warnIfMissed: false);
      await settle(tester);
      expect(key('export-secret-confirm'), findsNothing,
          reason: 'tapping the disabled toggle changes nothing (its tap '
              'handler is literally null)');
      // The safe direction stays available: the
      // §4b gate for `exportSecrets=OFF` is `readSource` alone.
      expect(semanticsEnabled(tester, 'export-confirm-button'), isTrue,
          reason: 'the saved-direction export needs only '
              'settings_read_source (§D2 item 1)');
      expect(tester.takeException(), isNull);
    });

    testWidgets('UI3-04: tapping Export runs the SAVED-version core read '
        'and hands the host an `AisetExportRequest` whose flags come '
        'from the CORE (`secretStripped` from `AisetExportResult`, '
        'verbatim=false for the OFF direction), then paints '
        '`exportDone` (§D2 sink seam + amendment-45 '
        'labeling; IO-01)', (tester) async {
      final ctrl = await controller(tester);
      // The fixture's `/api/token` is `secret: true` in
      // `kRenderDescriptor`, so the OFF direction strips it. Pin the
      // premise on the bytes the store actually holds.
      final revisionBefore = ctrl.snapshot!.sourceRevision;

      // The Completer-backed fake sink: an honest async host that
      // reports the write it "performed".
      final reply = Completer<AisetSinkOutcome>()
        ..complete(const AisetSinkOutcome(success: true));
      AisetExportRequest? sent;
      Future<AisetSinkOutcome?> sink(AisetExportRequest request) async {
        sent = request;
        return reply.future;
      }

      await openExport(tester, ctrl, sink: sink);

      await tester.ensureVisible(key('export-confirm-button'));
      await tester.tap(key('export-confirm-button'), warnIfMissed: false);
      await settle(tester);

      expect(tester.takeException(), isNull,
          reason: 'the happy path never throws through the widget');

      // The seam was reached exactly once, with the core's answer.
      final AisetExportRequest request = sent!;
      expect(request.secretStripped, isTrue,
          reason: 'kSixLeafDocument carries the `secret: true` '
              '`api.token`, and `exportSecrets` was OFF ⇒ the core '
              'omitted it, so the copy IS a secret-stripped copy '
              '(the flag is the CORE\'s, never a UI guess)');
      expect(request.verbatimWithSecrets, isFalse,
          reason: 'the ON direction was not chosen');
      expect(request.suggestedName, contains('cfg'),
          reason: 'the display-only suggestion names the document id');
      expect(request.suggestedName, endsWith('.json5'),
          reason: 'and carries the JSON5 suffix (§D2: `<documentId>.json5`)');
      // The exported bytes are the SAVED source with the secret
      // subtree ABSENT (a CST deletion, not a placeholder),
      // and the saved comment survives byte for byte.
      expect(request.text, isNot(contains(kRenderSecretMarker)),
          reason: 'no secret value may leave the seam on the safe path');
      expect(request.text, contains('the loudness knob'),
          reason: 'the omission is a CST deletion, so the '
              'stored comment survives (§4b)');
      expect(request.text, contains('volume'),
          reason: 'and the open part of the document is intact');

      // The outcome ladder: a written copy says `exportDone`, and the
      // amendment-45 label rides with it.
      expect(textOf(tester, 'export-outcome-headline'),
          AisetEditorStrings.exportDone,
          reason: 'the success line renders after the '
              'core AND the sink both answered OK');
      expect(textOf(tester, 'export-label'),
          AisetEditorStrings.exportSecretStrippedLabel,
          reason: 'the label is derived from the core\'s '
              'secretStripped flag (§D2 item 4)');

      // IO-01: a successful export changes neither the revision nor the
      // active settings. The panel reached no write gate at all.
      expect(ctrl.snapshot!.sourceRevision, revisionBefore,
          reason: 'the export is read-only: the revision is '
              'untouched (§D2 / IO-01)');
      expect(ctrl.stagedOperations, isEmpty,
          reason: 'and the draft is untouched — the panel never '
              'stages, validates or applies anything');
      expect(tester.takeException(), isNull);
    });

    testWidgets('UI3-05 (coordinator re-pin after wiring UI-3): with the '
        'exportSink seam wired, the `operations-export` overflow '
        'entry becomes ENABLED and its hint is the active '
        '`hintExport` resource; tapping it opens the panel body '
        'in the editor. Without the seam (the default), '
        'UI1-OVR-02/05 still pin the entry as disabled.', (tester) async {
      // 1. NO SINK: the entry stays disabled and the
      //    hint is the disabled variant (same as
      //    before UI-3 landed the seam on `AisetEditor`).
      final cNo = await controller(tester);
      tester.view.physicalSize = const Size(1200, 8000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(AisetEditor(controller: cNo));
      await tester.pump();
      // Open the overflow — ui-r2b (§7): the ONE
      // `toolbar-tools` menu, its entries addressed by painted label.
      await ToolsMenu.open(tester);
      expect(ToolsMenu.list(), findsOneWidget,
          reason: 'the menu opened');
      expect(ToolsMenu.entryEnabled(tester, 'operations-export'), isFalse,
          reason: 'no sink → entry stays disabled (§D0)');
      expect(ToolsMenu.entrySemantics(tester, 'operations-export'),
          AisetEditorStrings.hintExportDisabled);

      // 2. WITH A SINK: the entry becomes enabled; tapping it
      //    closes the overflow and mounts the Export panel body
      //    in the editor (the `export-panel` key is the
      //    panel's own root, defined in export_panel.dart).
      final cWith = await controller(tester);
      await tester.pumpWidget(AisetEditor(
        controller: cWith,
        exportSink: (req) async => const AisetSinkOutcome(success: true),
      ));
      await settle(tester);
      await ToolsMenu.open(tester);
      expect(ToolsMenu.entryEnabled(tester, 'operations-export'), isTrue,
          reason: 'a wired sink ENABLES the entry (§D0: '
              'no seam → no command; a seam → real command)');
      expect(ToolsMenu.entrySemantics(tester, 'operations-export'),
          AisetEditorStrings.hintExport,
          reason: 'the enabled hint is `hintExport`, not the disabled one');

      // Tap the enabled export entry: it closes the menu
      // and opens the panel in the body.
      await ToolsMenu.tapEntry(tester, 'operations-export');
      await settle(tester);
      expect(ToolsMenu.list(), findsNothing,
          reason: 'the enabled export entry closes the menu (§7: a floating '
              'surface keeps no content once an entry is selected)');
      expect(key('export-panel'), findsOneWidget,
          reason: 'the Export panel body mounts in the editor body-slot '
              'on the shared AisetEditorPanel scaffold (§D0/§D2)');
      // The panel's chrome is visible in the
      // same tree (title on the scaffold, and the array
      // note from the body).
      expect(key('panel-title'), findsOneWidget);
      expect(key('export-array-note'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
