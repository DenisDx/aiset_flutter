import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_utils/l10n_goldens.dart';
import 'test_utils/render_fixtures.dart';
import 'test_utils/tools_menu.dart';

// Stage-4 slice UI-2b (`proposal_stage4_service_operations.md` §D3,
// `SPEC.md` amendment 14, acceptance DOC-01): the REPAIR half of the
// Doctor panel — the three class checkboxes, the "Safe repair" preset,
// the Apply command that routes through `AisetService.doctor`
// with a `fix:` argument and the report's own revision pair, and
// the honest DOC-01 zero-write outcome.
//
// Deliberately NOT covered here (later slices): the rename-suggestion row
// rendering, amendment-44 masked-value display
// for `before`/`after` under a secret-governed issue (the
// core already guarantees `hasValues=false` on a blocked
// position, so no value is ever painted for a
// secret), and the "reload-and-rediagnose" recovery button (its
// render path is UI-2b's `outcomeErr == REVISION_CONFLICT` branch;
// testing the conflict requires a mid-apply external
// writer that is out of scope for this bounded slice).
//
// Conventions copied from the UI-2a suite: the editor pumped BARE, chrome
// asserted through the `AisetEditorStrings` goldens, the 6-pump `settle` drain,
// and the amendment-14 public `register -> load -> controller` fixture
// (NOT `AisetBootstrap`, which refuses to seed a descriptor-invalid
// document per amendment 11).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// A document that has ONLY a clampable issue (UI-2a test 3's
  /// fixture pattern; verified against the live core:
  /// report-only diagnosis yields 1 issue with `fix=clamp`
  /// and 1 skip row `class not requested: clamp`; a `clamp`-only
  /// apply sets `applied=true` and rewrites the store).
  final clampOnlyDocument =
      kSixLeafDocument.replaceFirst('volume: 0,', 'volume: 99,');

  /// A document that has BOTH a clampable issue AND a report-only
  /// `required` issue. Verified against the live core by probe:
  /// a `fix={clamp}` apply answers `applied=false`, skip reason
  /// `the document would still be invalid: /must [required]`, and the
  /// store is byte-unchanged. This is the DOC-01 case (amendment 14;
  /// proposal §B5: the batch is all-or-nothing).
  final doc01Document = kSixLeafDocument
      .replaceFirst('volume: 0,', 'volume: 99,')
      .replaceAll('  must: 1,\n', '');

  Finder key(String keyName) =>
      find.byKey(ValueKey<String>(keyName), skipOffstage: false);

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
    }
  }

  /// Opens the Doctor panel through the `Tools…` menu and settles its
  /// report-only diagnosis (the same path UI-2a's helper uses).
  ///
  /// ui-r2b retarget (`proposal_ui_update1.md` §7): the inline
  /// `toolbar-operations` overflow this pressed is retired and its list
  /// key `operations-menu` became the seam's `chrome-menu:toolbar-tools`.
  /// The entry is addressed by its painted label, so this keeps
  /// naming DOCTOR whatever position the §7 list holds it at.
  Future<void> openDoctor(WidgetTester tester) async {
    await ToolsMenu.open(tester);
    expect(ToolsMenu.list(), findsOneWidget,
        reason: 'precondition: the menu is open');
    await ToolsMenu.tapEntry(tester, 'operations-doctor');
    await settle(tester);
  }

  Future<_Harness> harness(
    String document, {
    Principal? actor,
  }) async {
    final store = AisetMemoryStorage(initialText: document);
    final service = AisetService()
      ..register(AisetDocumentRegistration(
        documentId: 'cfg',
        storage: store,
        descriptorSource: kRenderDescriptor,
      ));
    final controller = AisetEditorController(
      service: service,
      documentId: 'cfg',
      principal: actor ?? Principal.demo(),
      snapshot: await service.load('cfg', principal: Principal.demo()),
    );
    return (controller: controller, store: store);
  }

  Future<void> pumpEditor(
    WidgetTester tester,
    AisetEditorController controller, {
    Size stage = const Size(1200, 8000),
  }) async {
    tester.view.physicalSize = stage;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(AisetEditor(controller: controller));
    await tester.pump();
  }

  String paintedText(WidgetTester tester) {
    final buffer = StringBuffer();
    for (final element in find.byType(Text).evaluate()) {
      buffer
        ..writeln((element.widget as Text).data ?? '')
        ..writeln((element.widget as Text).textSpan?.toPlainText() ?? '');
    }
    for (final element in find.byType(EditableText).evaluate()) {
      buffer.writeln((element.widget as EditableText).controller.text);
    }
    return buffer.toString();
  }

  String textUnder(WidgetTester tester, String keyName) => tester
      .widget<Text>(
          find.descendant(of: key(keyName), matching: find.byType(Text)))
      .data!;

  String textOf(WidgetTester tester, String keyName) =>
      tester.widget<Text>(key(keyName)).data!;

  bool? semanticsEnabled(WidgetTester tester, String keyName) =>
      tester.widget<Semantics>(key(keyName)).properties.enabled;

  group('the Doctor repair controls and outcome (UI-2b §D3)', () {
    testWidgets('UI2b-01: three class rows render on a fresh open, all '
        '"Not selected", and tapping a row toggles only that row\'s '
        'Selected/Not selected chip', (tester) async {
      final h = await harness(clampOnlyDocument);
      await pumpEditor(tester, h.controller);
      await openDoctor(tester);

      // All three class rows are present. Their key names are the CORE's
      // own `AisetDoctorFixClass.label` values (`clamp`, `coerce`,
      // `drop_unknown`), NOT chrome strings, so the UI cannot diverge
      // the label from the wire (`proposal_stage4_service_operations.md`
      // §B2 "the baseline labels verbatim").
      const classLabels = ['clamp', 'coerce', 'drop_unknown'];
      for (final label in classLabels) {
        expect(key('doctor-class-$label'), findsOneWidget,
            reason: 'class row "$label" renders');
        expect(key('doctor-class-state-$label'), findsOneWidget,
            reason: 'class state chip "$label" renders');
        expect(textUnder(tester, 'doctor-class-state-$label'),
            AisetEditorStrings.doctorClassUnselected,
            reason: '$label is Not selected initially (§D3: all OFF by '
                'default; the report-only run never pre-selects a class)');
      }
      // The class-name label itself is chrome (a gloss the
      // human reads), NOT the core's short label.
      expect(textUnder(tester, 'doctor-class-clamp'),
          AisetEditorStrings.doctorClassClamp);
      expect(textUnder(tester, 'doctor-class-coerce'),
          AisetEditorStrings.doctorClassCoerce);
      expect(textUnder(tester, 'doctor-class-drop_unknown'),
          AisetEditorStrings.doctorClassDropUnknown);

      // Tap the clamp row: only clamp flips.
      await tester.tap(key('doctor-class-clamp'), warnIfMissed: false);
      await settle(tester);
      expect(textUnder(tester, 'doctor-class-state-clamp'),
          AisetEditorStrings.doctorClassSelected);
      for (final other in const ['coerce', 'drop_unknown']) {
        expect(textUnder(tester, 'doctor-class-state-$other'),
            AisetEditorStrings.doctorClassUnselected,
            reason: '$other is still Not selected — one tap one class');
      }
      // The §D0 tap-outside rule still applies to the tree body,
      // not to the panel's own rows: the panel remains open.
      expect(key('doctor-panel'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('UI2b-02: safe-repair + apply CLAMPS the value, commits '
        'through the core\'s delegated applyOperations, refreshes the tree, '
        'and prints the "Repairs applied" outcome line (all-or-'
        'nothing batch, proposal §B3/§B5)', (tester) async {
      final h = await harness(clampOnlyDocument);
      await pumpEditor(tester, h.controller);
      final storeBefore = h.store.text;
      expect(storeBefore, contains('volume: 99'),
          reason: 'precondition: the clampable value is on disk');

      await openDoctor(tester);

      // Safe repair: selection becomes {clamp} (this is the
      // §D3 mapping of the baseline's `fix: true` -> `SAFE_CLASSES =
      // ('clamp',)` — the ONLY class that auto-apply is honest about).
      await tester.tap(key('doctor-safe-repair'), warnIfMissed: false);
      await settle(tester);
      expect(textUnder(tester, 'doctor-class-state-clamp'),
          AisetEditorStrings.doctorClassSelected,
          reason: 'Safe repair selected the clamp class');
      expect(textUnder(tester, 'doctor-class-state-coerce'),
          AisetEditorStrings.doctorClassUnselected);
      expect(textUnder(tester, 'doctor-class-state-drop_unknown'),
          AisetEditorStrings.doctorClassUnselected);

      // The §D3 confirmation list: the planned repair appears
      // BEFORE the Apply command runs, so the user sees exactly what would be
      // written. The core's own `/ui/volume` path, its `70000 ->
      // 65535`-style shape (99 -> 10 here), and its class chip.
      expect(key('doctor-planned-repairs'), findsOneWidget);
      expect(key('doctor-planned:0'), findsOneWidget,
          reason: 'one planned repair listed for the /ui/volume issue');
      final planned = textOf(tester, 'doctor-planned:0');
      expect(planned, contains('/ui/volume'),
          reason: 'the plan names the pointer');
      expect(planned, contains('99'), reason: 'the plan shows the pre-value');
      expect(planned, contains('10'), reason: 'the plan shows the post-value');

      // Apply: this is the panel's ONLY write path. It calls
      // `AisetService.doctor(fix: classes({clamp}), expected: <report pair>)`,
      // which internally delegates to `applyOperations` (proposal §B3). The
      // widget never builds operations and never calls a write
      // surface directly.
      await tester.tap(key('doctor-apply'), warnIfMissed: false);
      // The apply runs `service.doctor(...)` then `controller.reload()`
      // (fire-and-forget after a successful apply, so the tree and the
      // chips reflect the committed value). Give both enough pump cycles.
      for (var i = 0; i < 12; i++) {
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 40));
      }

      expect(tester.takeException(), isNull,
          reason: 'the happy path never throws through the widget');

      // The panel is still open (nothing closed it). Its outcome line is the
      // §D3 "Repairs applied — <token>" string, and the token
      // is the core's `newRevision` (never a chrome literal).
      expect(key('doctor-outcome'), findsOneWidget,
          reason: 'the outcome line renders');
      final outcome = textOf(tester, 'doctor-outcome');
      expect(outcome, contains(AisetEditorStrings.doctorAppliedOk),
          reason: '"Repairs applied" is present in the outcome line');
      expect(outcome, isNot(contains(AisetEditorStrings.doctorNotApplied)),
          reason: 'a successful apply never says "Nothing was written"');

      // The write landed: the store now carries `volume: 10`
      // and no longer carries `volume: 99`.
      final storeAfter = h.store.text;
      expect(storeAfter, isNot(contains('volume: 99')),
          reason: 'the clamp ran on disk');
      expect(storeAfter, contains('volume: 10'),
          reason: 'and the clamped value is what is stored');

      // The panel re-diagnosed after reload and now reports the
      // document as valid (no more `/ui/volume` `maximum` issue). The
      // `doctor-status-validity` line is `chrome.doctorValid`.
      expect(key('doctor-status-validity'), findsOneWidget);
      expect(textOf(tester, 'doctor-status-validity'),
          AisetEditorStrings.doctorValid,
          reason: 'after the clamp, the diagnosis finds the '
              'document valid');

      // After a successful apply the selection is spent (§D3): all three
      // class rows return to `doctorClassUnselected`.
      for (final label in const ['clamp', 'coerce', 'drop_unknown']) {
        expect(textUnder(tester, 'doctor-class-state-$label'),
            AisetEditorStrings.doctorClassUnselected,
            reason: '$label returns to Not selected after a successful '
                'apply (the selection is one-shot per §D3)');
      }
    });

    testWidgets('UI2b-03 (DOC-01): when the requested classes leave '
        'any report-only issue unresolved, NOTHING is written, the panel '
        'paints the "Nothing was written" line, and the skip row carries '
        'the core\'s verbatim "would still be invalid" reason (amendment '
        '14, §B5 composition with §B3 atomicity)', (tester) async {
      // Fixture verified against the live core by probe: a doc with
      // `volume: 99` AND no `must` yields TWO issues — `/ui/volume`
      // fix=clamp and `/must` fix=null (required). Selecting only
      // `clamp` triggers the DOC-01 all-repaired-or-nothing gate: the
      // core answers `applied=false` with the skip row
      // `"the document would still be invalid: /must [required]"` and the
      // store is byte-unchanged.
      expect(doc01Document, isNot(contains('must: 1')),
          reason: 'fixture setup: the required key is absent');
      expect(doc01Document, contains('volume: 99'),
          reason: 'fixture setup: the clampable value is present');

      final h = await harness(doc01Document);
      await pumpEditor(tester, h.controller);
      final storeBefore = h.store.text;

      await openDoctor(tester);
      // Two issue rows (both rendered): the clampable one and the
      // report-only one.
      expect(key('doctor-issue-text:0'), findsOneWidget);
      expect(key('doctor-issue-text:1'), findsOneWidget);
      // The second row has fix=null, so its class chip reads the ARB
      // "Report-only — no automatic fix" (proposal §B2 "everything else
      // is report-only with fix: null").
      expect(textUnder(tester, 'doctor-issue-fix:1'),
          AisetEditorStrings.doctorFixNone);

      // Select clamp ONLY (the "Safe repair" shortcut does exactly
      // this — one tap one class).
      await tester.tap(key('doctor-safe-repair'), warnIfMissed: false);
      await settle(tester);

      // The confirmation list contains the one planned clamp
      // (index 0 of report.issues), and the `doctorConfirmDoc01` line names
      // the DOC-01 rule up front (§D3: the user is never surprised by
      // a zero-write answer).
      expect(key('doctor-planned-class:0'), findsOneWidget);
      expect(paintedText(tester), contains(AisetEditorStrings.doctorConfirmDoc01),
          reason: 'the §D3 pre-apply note is painted BEFORE the user commits');

      // Apply.
      await tester.tap(key('doctor-apply'), warnIfMissed: false);
      for (var i = 0; i < 12; i++) {
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 40));
      }
      expect(tester.takeException(), isNull);

      // Outcome: the DOC-01 branch of the §D3 outcome ladder paints
      // `chrome.doctorNotApplied` under the key `doctor-outcome`. There
      // is NO `Repairs applied` line, and no exception (this is a
      // normal answer, not a bug).
      expect(key('doctor-outcome'), findsOneWidget);
      expect(textOf(tester, 'doctor-outcome'),
          AisetEditorStrings.doctorNotApplied,
          reason: 'the DOC-01 zero-write line (§D3)');

      // Nothing was written: the store text is byte-identical.
      expect(h.store.text, storeBefore,
          reason: '§B5 + amendment 14: a partial repair must not '
              'touch disk; the clamp did NOT happen because the required '
              'issue remains');

      // The refreshed report (returned by the apply and stored in
      // `_doctorReport`) has the CORE'S own verbatim skip reason string.
      // This is the cross-surface contract §B fixes — the panel does NOT
      // paraphrase the core's wording away.
      final painted = paintedText(tester);
      expect(painted, contains('the document would still be invalid:'),
          reason: 'the skip reason stays verbatim');
      expect(painted, contains('/must [required]'),
          reason: 'and names the pointer+rule that made the full '
              'repair impossible');
      // The §D3 skip-classification chip is deferred to a
      // follow-up: the current lib renders the CORE's verbatim reason
      // string and no UI-side `doctorSkip*` chip (the §B cross-surface
      // contract is satisfied by the verbatim text itself).
      // The verbatim assertion above is what proves the
      // behavior, not the chip.
    });

    testWidgets('UI2b-04: a principal without settings_write sees '
        'the report and the class checkboxes, but Apply is DISABLED and a '
        'visible permission hint is painted (§D0: '
        'advisory enablement is chrome only; the service still '
        're-checks every call, HUI-09)', (tester) async {
      // Read-only-but-can-diagnose: this principal has readEffective
      // (so `doctor()` runs — §D3's read gate) but NOT write (so the
      // panel's Apply stays disabled and the visible permission hint
      // is painted). We do NOT use the `Principal('ui2b-readonly', {})`
      // shape because §D3's gate for the read itself
      // requires readEffective, and I want the panel to show a report not
      // a FORBIDDEN line here (UI-2a's test 5 already covers the
      // refusal path).
      final readOnly = Principal('ui2b-no-write', const {
        AisetPermission.readEffective,
        AisetPermission.readSource,
      });
      expect(readOnly.has(AisetPermission.write), isFalse,
          reason: 'precondition: the principal has no write permission');
      expect(readOnly.has(AisetPermission.readEffective), isTrue,
          reason: 'precondition: the principal CAN ask for a diagnosis');

      final h = await harness(clampOnlyDocument, actor: readOnly);
      await pumpEditor(tester, h.controller);
      final storeBefore = h.store.text;

      await openDoctor(tester);

      // The report renders fine (this principal can read).
      expect(key('doctor-panel-status'), findsOneWidget);
      expect(key('doctor-panel-issues'), findsOneWidget);
      expect(textOf(tester, 'doctor-status-validity'),
          AisetEditorStrings.doctorInvalid);
      // And the repair controls are visible too.
      expect(key('doctor-class-clamp'), findsOneWidget);
      expect(key('doctor-safe-repair'), findsOneWidget);
      expect(key('doctor-apply'), findsOneWidget);

      // Apply is disabled: `canWrite && selected.isNotEmpty && !applying`
      // is false on `canWrite` regardless of selection.
      expect(semanticsEnabled(tester, 'doctor-apply'), isFalse,
          reason: 'a non-writer cannot fire Apply (§D3: '
              '"Apply control is enabled only when canWrite")');
      // Selecting a class does NOT enable Apply (still no
      // write permission).
      await tester.tap(key('doctor-class-clamp'), warnIfMissed: false);
      await settle(tester);
      expect(textUnder(tester, 'doctor-class-state-clamp'),
          AisetEditorStrings.doctorClassSelected,
          reason: 'selection is still allowed (it is only a '
              'chrome-level UI state; §D3 keeps the checkbox '
              'enabled so a user can preview what they would repair)');
      expect(semanticsEnabled(tester, 'doctor-apply'), isFalse,
          reason: 'even with a class selected, no-write principal '
              'cannot apply');
      // The hint names WHY (amendment 40: the disabled state must
      // explain itself, not just gray out).
      expect(
          tester.widget<Semantics>(key('doctor-apply')).properties.label,
          AisetEditorStrings.doctorPermissionHint);
      // The §D3 rule (a line below the two buttons) — visible so a
      // screen reader / narrow viewport does not have to hover:
      expect(key('doctor-permission-hint'), findsOneWidget);
      expect(textOf(tester, 'doctor-permission-hint'),
          AisetEditorStrings.doctorPermissionHint);

      // Nothing happened to disk (both because the tap cannot fire
      // AND because the service would refuse anyway — this
      // test asserts only the WIDGET's contract; the service-level
      // guarantee is core-slice s4e-doctor-core territory with its own 39 tests).
      expect(h.store.text, storeBefore,
          reason: 'the panel wrote nothing (as expected)');
      expect(tester.takeException(), isNull);
    });
  });
}

typedef _Harness = ({AisetEditorController controller, AisetMemoryStorage store});
