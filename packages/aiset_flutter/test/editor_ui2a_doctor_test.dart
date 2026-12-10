import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_utils/l10n_goldens.dart';
import 'test_utils/render_fixtures.dart';
import 'test_utils/tools_menu.dart';

// Stage-4 slice UI-2a (`proposal_stage4_service_operations.md` §D3,
// `SPEC.md` amendment 14, acceptance DOC-01): the DISPLAY half of the
// Doctor command. The overflow entry opens an inline panel showing the
// READ-ONLY, report-only diagnosis (`AisetService.doctor` with the core's
// default `AisetDoctorFixRequest.none()`, i.e. zero writes).
//
// Deliberately NOT covered here — slice UI-2b: the fix-class checkboxes, the
// repair command with its `fix:` argument and `expected:` revision pair, the
// REVISION_CONFLICT reload-and-re-diagnose path, the applied-report refresh,
// and the skip-reason classification chips.
//
// Conventions copied from the UI-1/4d suites (`editor_ui1_scaffold_test.dart`,
// `editor_raw_source_test.dart`): the editor pumped BARE, chrome asserted
// through the `AisetEditorStrings` goldens, and the 6-pump `settle` drain.
//
// The fixture document goes through the amendment-14 public
// `register -> load -> controller` wiring rather than `openRenderController`'s
// bootstrap, because `AisetBootstrap` REFUSES to seed a document that violates
// its descriptor (`SPEC.md` amendment 11 — the same precondition
// `editor_tree_rendering_test.dart`'s invalid-on-disk case documents).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// The clean document of `render_fixtures.dart`. The core's own
  /// report-only diagnosis of it (verified against the real service
  /// before this file was written) is `valid: true`, zero issues,
  /// zero skips.
  final validDocument = kSixLeafDocument;

  /// The invalid document: `/ui/volume` exceeds its declared `maximum: 10`.
  /// The core's report for it is ONE `error` issue — `maximum` at
  /// `/ui/volume`, annotated `fix: clamp` — plus the skip row
  /// `class not requested: clamp` the report-only run always produces for
  /// a repairability it was not asked to apply.
  final invalidDocument =
      validDocument.replaceFirst('volume: 0,', 'volume: 99,');

  Finder key(String keyName) =>
      find.byKey(ValueKey<String>(keyName), skipOffstage: false);

  /// Drains the async diagnosis (the 4d/UI-1 settle pattern).
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
    }
  }

  /// The service+store+controller triple over [document], wired as
  /// `SPEC.md` amendment 14 prescribes. [actor] is the principal the EDITOR
  /// acts as; the initial snapshot is always read by the permitted demo
  /// principal so the tree has something to render.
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

  /// Everything the shell paints as text: every `Text` line
  /// plus every editable buffer (the marker scans of the suite family
  /// read both).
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

  /// The visible text a widget with [keyName] IS (a `_DoctorLine`
  /// puts its key on the `Text` itself).
  String textOf(WidgetTester tester, String keyName) =>
      tester.widget<Text>(key(keyName)).data!;

  /// The visible label under an affordance key (the
  /// `editor_ui1_scaffold_test.dart` reader: a `_FlatButton`/`_ChipBox`
  /// puts its key on the `Semantics` and the label inside it).
  String textUnder(WidgetTester tester, String keyName) => tester
      .widget<Text>(
          find.descendant(of: key(keyName), matching: find.byType(Text)))
      .data!;

  /// Opens the Doctor panel through the `Tools…` menu and settles
  /// its diagnosis.
  ///
  /// ui-r2b retarget (`proposal_ui_update1.md` §7): the inline
  /// `toolbar-operations` overflow this helper pressed is retired, and
  /// its list key `operations-menu` is replaced by the seam's own
  /// `chrome-menu:toolbar-tools`. The Doctor entry is addressed by its
  /// painted label, so this stays a statement about DOCTOR whatever
  /// position the §7 list holds it at.
  Future<void> openDoctor(WidgetTester tester) async {
    await ToolsMenu.open(tester);
    expect(ToolsMenu.list(), findsOneWidget,
        reason: 'precondition: the menu is open');
    await ToolsMenu.tapEntry(tester, 'operations-doctor');
    await settle(tester);
  }

  group('the Doctor command and its panel (UI-2a §D3)', () {
    testWidgets('UI2a-01: the Doctor command is ENABLED, opens the panel on the '
        'shared scaffold, and closes the overflow (selecting a command must not '
        'leave its list open under the panel)', (tester) async {
      final h = await harness(validDocument);
      await pumpEditor(tester, h.controller);
      expect(key('doctor-panel'), findsNothing, reason: 'closed by default');

      // The UI-1 §B order, now inside the ONE `Tools…` menu (§7):
      // Import/Export stay disabled until the host wires their seam,
      // Doctor is enabled (UI-2a) and LKG is enabled (UI-5), each with
      // its enabled `hint*` resource, not the `hint*Disabled` one.
      await ToolsMenu.open(tester);
      expect(ToolsMenu.entryLabel(tester, 'operations-doctor'),
          AisetEditorStrings.actionDoctor);
      expect(ToolsMenu.entryEnabled(tester, 'operations-doctor'), isTrue,
          reason: 'UI-2a wires the Doctor seam, so §D0 lets the entry act');
      expect(ToolsMenu.entrySemantics(tester, 'operations-doctor'),
          AisetEditorStrings.hintDoctor);
      for (final stillDisabled in const [
        'operations-import',
        'operations-export',
      ]) {
        expect(ToolsMenu.entryEnabled(tester, stillDisabled), isFalse,
            reason: '$stillDisabled stays a disabled command until its own '
                'slice wires its seam (§D0)');
      }
      // UI-5 made LKG a real command too (§D4: a live read-only query
      // needs no host seam), so it joins Doctor as an ENABLED entry.
      expect(ToolsMenu.entryEnabled(tester, 'operations-lkg'), isTrue,
          reason: 'operations-lkg is ENABLED since UI-5 (§D4: the command '
              'is always available and runs on demand)');
      // The list is still open here: a disabled tap changes nothing
      // (UI-1's pinned behavior) and the doctor entry is the next action.
      await ToolsMenu.tapEntry(tester, 'operations-doctor');
      await settle(tester);

      expect(key('panel'), findsOneWidget,
          reason: 'the panel renders on the UI-1 AisetEditorPanel scaffold');
      expect(key('doctor-panel'), findsOneWidget);
      expect(key('doctor-panel-status'), findsOneWidget);
      expect(textUnder(tester, 'panel-close'), AisetEditorStrings.panelClose);
      expect(tester.widget<Text>(key('panel-title')).data,
          AisetEditorStrings.doctorTitle);
      expect(ToolsMenu.list(), findsNothing,
          reason: 'the menu is gone once Doctor was selected (§7: selecting '
              'an entry closes the menu it came from)');
      expect(tester.takeException(), isNull);

      // The §D0 close affordance.
      await tester.tap(key('panel-close'), warnIfMissed: false);
      await tester.pump();
      expect(key('doctor-panel'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('UI2a-02: a VALID document renders the valid status line and NO '
        'issue or skip section, and the report-only diagnosis wrote nothing',
        (tester) async {
      final h = await harness(validDocument);
      await pumpEditor(tester, h.controller);
      final before = h.store.text;

      await openDoctor(tester);

      expect(key('doctor-panel-status'), findsOneWidget);
      final painted = paintedText(tester);
      expect(painted, contains(AisetEditorStrings.doctorValid),
          reason: 'the core reports the document valid');
      expect(painted, isNot(contains(AisetEditorStrings.doctorInvalid)));
      expect(textOf(tester, 'doctor-status-validity'), AisetEditorStrings.doctorValid);
      // Zero issue rows: neither the issues nor the skips section renders at
      // all for an empty report (§D3 renders sections, not placeholder noise).
      expect(key('doctor-panel-issues'), findsNothing);
      expect(key('doctor-panel-skips'), findsNothing);
      expect(key('doctor-issue-text:0'), findsNothing);
      expect(key('doctor-skip-text:0'), findsNothing);
      // §D3's report-only contract: the default `fix` requests no repair.
      expect(h.store.text, before,
          reason: 'a report-only diagnosis writes nothing at all');
      expect(tester.takeException(), isNull);
    });

    testWidgets('UI2a-03: an INVALID document renders the invalid status, the '
        'revision pair, the issue row (severity / path / rule / message + '
        'fix class) and the skip row, all from the CORE report verbatim',
        (tester) async {
      final h = await harness(invalidDocument);
      await pumpEditor(tester, h.controller);
      final before = h.store.text;

      await openDoctor(tester);

      expect(key('doctor-panel-status'), findsOneWidget);
      expect(key('doctor-panel-issues'), findsOneWidget);
      expect(key('doctor-panel-skips'), findsOneWidget);
      final painted = paintedText(tester);
      expect(painted, contains(AisetEditorStrings.doctorInvalid));
      expect(painted, isNot(contains(AisetEditorStrings.doctorValid)));
      // The revision pair the diagnosis was made at (tokens only,
      // values-free), shown because the document is invalid.
      expect(key('doctor-status-revisions'), findsOneWidget);
      final revisions = tester.widget<Text>(key('doctor-status-revisions')).data!;
      expect(revisions, contains('/'), reason: 'the pair separator');
      expect(revisions.split('/').every((part) => part.trim().isNotEmpty),
          isTrue,
          reason: 'both revision tokens of the report are painted');
      // The issue row: the core's own path, rule name and message.
      expect(key('doctor-issue-text:0'), findsOneWidget);
      final row = tester.widget<Text>(key('doctor-issue-text:0')).data!;
      expect(row, contains('/ui/volume'), reason: 'the core pointer');
      expect(row, contains('maximum'), reason: 'the stable rule name');
      expect(row, contains('Must be at most 10'),
          reason: 'the core message, values-free (amendment 26)');
      // The severity chip (existing ARB vocabulary) and the class chip
      // (the CORE's own label — `doctorClass*` ARB names are UI-2b's).
      expect(textUnder(tester, 'doctor-issue-severity:0'),
          AisetEditorStrings.severityError);
      expect(textUnder(tester, 'doctor-issue-fix:0'), 'clamp');
      // The report-only run leaves the repair unrequested, which the core
      // reports as a skip row with its verbatim wording (§D3).
      expect(key('doctor-skip-text:0'), findsOneWidget);
      expect(painted, contains('class not requested: clamp'));
      expect(h.store.text, before,
          reason: 'display-only: nothing in this panel reaches the store');
      expect(tester.takeException(), isNull);
    });

    testWidgets('UI2a-04: closing the panel DROPS the report buffers, and a '
        'controller swap closes the panel and never repaints the old document\'s '
        'report (the §D0 generation-guard rule)', (tester) async {
      final stale = await harness(invalidDocument);
      await pumpEditor(tester, stale.controller);
      await openDoctor(tester);
      expect(paintedText(tester), contains(AisetEditorStrings.doctorInvalid),
          reason: 'precondition: the report is painted');

      // (a) Close drops every buffer.
      await tester.tap(key('panel-close'), warnIfMissed: false);
      await tester.pump();
      expect(key('doctor-panel'), findsNothing);
      expect(key('doctor-panel-status'), findsNothing);
      expect(key('doctor-panel-issues'), findsNothing);
      expect(key('doctor-panel-skips'), findsNothing);
      expect(paintedText(tester), isNot(contains('class not requested: clamp')),
          reason: 'a document-derived report never outlives its panel (§D0)');

      // (b) A controller swap closes the panel with the rest of the
      // per-document view state, and keeps nothing of the old report.
      await openDoctor(tester);
      expect(key('doctor-panel-status'), findsOneWidget);
      final fresh = await harness(validDocument);
      await tester.pumpWidget(AisetEditor(controller: fresh.controller));
      await settle(tester);
      expect(key('doctor-panel'), findsNothing,
          reason: 'a controller swap closes the Doctor panel (§D0)');
      final afterSwap = paintedText(tester);
      expect(afterSwap, isNot(contains(AisetEditorStrings.doctorInvalid)),
          reason: 'the old report is not painted under the new controller');
      expect(afterSwap, isNot(contains('class not requested: clamp')));
      expect(tester.takeException(), isNull);
    });

    testWidgets('UI2a-05: a diagnosis the service REFUSES (a principal without '
        'settings_read_effective) renders the stable code in the panel and '
        'crashes nothing', (tester) async {
      // VERIFIED AGAINST THE CORE, not assumed: `AisetService.doctor` gates on
      // `settings_read_effective` with the pipeline's `_require`
      // (`service.dart:1695`), which THROWS `AisetFailure(FORBIDDEN)` —
      // unlike `importDocument`/`exportDocument`, which answer with a result
      // `failure`. §D0's rule for a throwing surface is: catch it, render its
      // stable code, never let it escape the widget.
      const missingPermission = AisetPermission.readEffective;
      final noEffectiveRead = Principal('ui2a-no-effective', const <String>{});
      final h = await harness(validDocument, actor: noEffectiveRead);
      expect(noEffectiveRead.has(missingPermission), isFalse,
          reason: 'precondition: the actor cannot ask for a diagnosis');
      await pumpEditor(tester, h.controller);
      final before = h.store.text;

      await openDoctor(tester);

      expect(tester.takeException(), isNull,
          reason: 'the thrown FORBIDDEN is caught and rendered, never rethrown '
              'into the tree');
      expect(key('doctor-panel'), findsOneWidget,
          reason: 'the panel still opens; the refusal is its content');
      expect(key('doctor-failure'), findsOneWidget);
      final painted = paintedText(tester);
      expect(painted, contains(AisetErrorCode.forbidden),
          reason: 'the amendment-26 stable code of the refusal is shown');
      expect(painted, contains(missingPermission),
          reason: 'and the core message names the permission it wanted');
      expect(painted, isNot(contains(AisetEditorStrings.doctorValid)),
          reason: 'a refused diagnosis must not render a report it never got');
      expect(key('doctor-panel-status'), findsNothing);
      expect(key('doctor-panel-issues'), findsNothing);
      expect(h.store.text, before, reason: 'a refusal writes nothing');
      expect(tester.takeException(), isNull);
    });
  });
}

/// The service fixture of this suite: the editor controller and the
/// memory store behind it, so a case can prove the stored bytes are
/// untouched.
typedef _Harness = ({AisetEditorController controller, AisetMemoryStorage store});
