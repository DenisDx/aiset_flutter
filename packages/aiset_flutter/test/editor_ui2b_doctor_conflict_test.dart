import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_utils/l10n_goldens.dart';
import 'test_utils/render_fixtures.dart';
import 'test_utils/tools_menu.dart';

// PLACEMENT-READY shipped regression test for finding T4-02.
// Intended path: packages/aiset_flutter/test/editor_ui2b_doctor_conflict_test.dart
// (a NEW file; the tester's enforced edit profile blocks the
// `packages/**/test/*_test.dart` path, so the coordinator places it).
//
// Stage-4 finding T4-02 (HIGH): the §D3 REVISION_CONFLICT rung of the Doctor
// panel. This is the TEST half of the fix proposal
// `proposal_stage4_service_operations.md` §UI-2b left open:
// `editor_ui2b_doctor_test.dart` excludes exactly this rung ("testing the
// conflict requires a mid-apply external writer that is out of scope for
// this bounded slice").
//
// THE RUNG UNDER TEST — the DELEGATED-WRITE conflict.
// `service.doctor` diagnoses from the state it CACHES and repairs through
// ONE delegated `applyOperations` (proposal §B3). When a second window moves
// the store after that cache was filled, the revision precondition of the call
// still PASSES (`_checkPair` compares against the same stale cache), and the
// conflict only surfaces in the delegated write's own recheck, where the core
// answers it as a VALUE: a refusal whose `REVISION_CONFLICT` message reaches
// the panel as skip rows. Before the T4-02 fix the panel rendered those as
// ordinary skips, so §D3's conflict rung — the outcome line
// plus "Reload & re-diagnose" — sat UNREACHABLE. The detection lives in
// `_AisetEditorState._doctorApply` (`kDoctorConflictSkipReason`).
//
// WHY THE OTHER SHAPES CANNOT PIN THIS, and what makes
// this one deterministic (non-timing-dependent):
//  * TWO CONTROLLERS OVER ONE SERVICE cannot show it: the 4f live
//    subscription re-adopts the external commit on A's microtask, so the panel
//    re-diagnoses the NEW base before Apply can ever fire the stale pair.
//  * TAPPING WITHOUT SETTLING would dodge that, but it is
//    pump-order-sensitive, i.e. flaky. This test does neither.
//  * THE SHAPE USED HERE mirrors the core's own deterministic-race
//    fixture and `editor_ui4a_import_test.dart` UI4a-04 part B: ONE
//    memory store with TWO `AisetService` runtimes over it. The editor's
//    runtime keeps the stale cached revision; `external` is the
//    other window. A commit through `external` notifies NOBODY
//    (`service.subscribe` registers per service, and `AisetMemoryStorage`
//    declares `changeNotifications: false`), so the open panel provably stays
//    on the stale diagnosis — asserted below before the Apply — and the
//    conflict is landed by the delegated write's recheck instead of by an
//    early precondition throw.
//
// The external commit writes bytes that are VALID against the
// descriptor (it clamps `/ui/volume` into range and fills the
// declared `/extra`), which serves two purposes: the write
// is genuinely STORED, so the base really moves, and the post-recovery report
// is an unmistakable CONTRAST to the stale one — valid / no issues / no
// skips versus invalid / one clamp issue / one conflict skip. That flip is
// the observable proof that "Reload & re-diagnose" re-read the NEW base
// rather than re-painting the stale report.
//
// Test scaffolding only: nothing in `lib/` is changed and no
// ARB key is added — the shared `AisetMemoryStorage` and
// the public service API already provide every seam this needs, so the
// single-write-path and notify-gate invariants are untouched.
//
// Conventions copied from the UI-2a/UI-2b suites: the editor pumped BARE,
// chrome asserted through the `AisetEditorStrings` goldens, the 6-pump
// `settle` for a read or a selection, and the 12-cycle drain of
// UI2b-02/03 for the apply/reload chain.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// §B's cross-surface contract: the core's verbatim `REVISION_CONFLICT`
  /// refusal message — what `_commit` words it with and what
  /// lands in [AisetDoctorSkip.reason].
  ///
  /// `_AisetEditorState.kDoctorConflictSkipReason` is a PRIVATE COPY of these
  /// same words, and the rung renders only while the two agree. Pinning
  /// the literal here is therefore the tripwire the finding asks for: if the
  /// core's wording ever changes, the comparison silently goes
  /// dead and THIS test fails instead of the rung disappearing quietly.
  const conflictReason =
      'The document changed while the candidate was prepared; re-read before saving';

  /// The external window's marker value, at a DIFFERENT pointer than the
  /// repair's, so the test can tell "the panel re-read the other window's
  /// bytes" apart from "the panel re-clamped on its own".
  const externalValue = 'ext-9';

  /// A document with exactly ONE clampable issue: `/ui/volume` 99 over
  /// the descriptor's `maximum: 10`. Verified against the live core by
  /// the UI2b-01/02 fixtures: a report-only run yields 1 `fix: clamp`
  /// issue, and a `clamp`-only apply is a real one-plan batch that
  /// reaches the delegated write.
  final clampOnlyDocument =
      kSixLeafDocument.replaceFirst('volume: 0,', 'volume: 99,');

  Finder key(String keyName) =>
      find.byKey(ValueKey<String>(keyName), skipOffstage: false);

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
    }
  }

  /// The apply/reload drain at UI2b-02's 12-cycle bound: a doctor
  /// apply chains `service.doctor` → the delegated `applyOperations` →
  /// its recheck + adopted re-read, and the recovery chains
  /// `controller.reload()` → the tree-cache refresh → the re-diagnosis.
  Future<void> drain(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
    }
  }

  /// ONE store, TWO service runtimes over it — the core's own
  /// winner/loser race shape. `service` backs the editor; `external` is the
  /// other window. Each keeps its own cached revision, which is exactly what
  /// lets the store move UNDER the diagnosis. (The plain single-runtime
  /// fixture of UI2b-01..04 is NOT reused: it has no second writer.)
  Future<_RaceHarness> raceHarness(String document) async {
    final store = AisetMemoryStorage(initialText: document);
    AisetDocumentRegistration registration() => AisetDocumentRegistration(
          documentId: 'cfg',
          storage: store,
          descriptorSource: kRenderDescriptor,
        );
    final service = AisetService()..register(registration());
    final external = AisetService()..register(registration());
    final controller = AisetEditorController(
      service: service,
      documentId: 'cfg',
      principal: Principal.demo(),
      snapshot: await service.load('cfg', principal: Principal.demo()),
    );
    expect(identical(service, external), isFalse,
        reason: 'precondition: two runtimes over one store');
    return (
      controller: controller,
      service: service,
      external: external,
      store: store,
    );
  }

  /// The other window's commit: a real `applyOperations` through the
  /// SECOND service over the SAME store, exactly like a concurrent process
  /// (the analogue of UI4a-04 part B). Returns the revision the store now holds.
  ///
  /// Both operations are needed: the clamp makes the candidate VALID so the
  /// write is actually stored and the base really moves, and `/extra` is the
  /// unrelated-pointer marker the recovery half reads back.
  Future<String> externalCommit(_RaceHarness h) async {
    final snap = await h.external.load('cfg', principal: Principal.demo());
    final write = await h.external.applyOperations(
      'cfg',
      const [
        AisetOperation(
            kind: AisetOperationKind.set, path: '/ui/volume', valueText: '10'),
        AisetOperation(
            kind: AisetOperationKind.set,
            path: '/extra',
            valueText: '"$externalValue"'),
      ],
      expected: RevisionPair(
          source: snap.sourceRevision,
          descriptor: snap.descriptorRevision),
      principal: Principal.demo(),
    );
    expect(write.stored, isTrue, reason: 'fixture: ${write.failure}');
    expect(h.store.text, contains('"$externalValue"'),
        reason: 'fixture: the external write landed on the shared store');
    return write.revision;
  }

  Future<void> pumpEditor(
    WidgetTester tester,
    AisetEditorController controller,
  ) async {
    tester.view.physicalSize = const Size(1200, 8000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(AisetEditor(controller: controller));
    await tester.pump();
  }

  /// Opens the Doctor panel through the `Tools…` menu and settles its
  /// report-only diagnosis (the same path UI-2a's helper uses).
  ///
  /// ui-r2b retarget (`proposal_ui_update1.md` §7): the inline
  /// `toolbar-operations` overflow is retired and its list key
  /// `operations-menu` became the seam's `chrome-menu:toolbar-tools`.
  /// The entry is addressed by its painted label, so this keeps
  /// naming DOCTOR whatever position the §7 list holds it at.
  Future<void> openDoctor(WidgetTester tester) async {
    await ToolsMenu.open(tester);
    expect(ToolsMenu.list(), findsOneWidget,
        reason: 'precondition: the menu is open');
    await ToolsMenu.tapEntry(tester, 'operations-doctor');
    await settle(tester);
  }

  String textOf(WidgetTester tester, String keyName) =>
      tester.widget<Text>(key(keyName)).data!;

  bool? semanticsEnabled(WidgetTester tester, String keyName) =>
      tester.widget<Semantics>(key(keyName)).properties.enabled;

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

  /// The validity word of the ON-SCREEN report — the fact that distinguishes
  /// the stale diagnosis from a re-diagnosis over the moved base.
  String reportValidity(WidgetTester tester) =>
      textOf(tester, 'doctor-status-validity');

  /// The revision token the on-screen report was diagnosed at.
  /// `_DoctorStatus` paints the pair only for an invalid document, so this IS
  /// readable while the conflict report is up.
  String reportRevision(WidgetTester tester) {
    expect(key('doctor-status-revisions'), findsOneWidget,
        reason: 'precondition: the panel shows the report\'s revision pair');
    return textOf(tester, 'doctor-status-revisions').split(' / ').first;
  }

  group('the Doctor §D3 REVISION_CONFLICT rung (finding T4-02)', () {
    testWidgets(
        'UI2b-05: an external commit between the diagnosis and the '
        'delegated apply makes the panel render the REVISION_CONFLICT outcome '
        'plus a working "Reload & re-diagnose" — NOT merely ordinary skip rows '
        '— and that control re-reads and re-diagnoses against the NEW base '
        '(§D3, DOC-01 all-or-nothing, amendment 8)', (tester) async {
      final h = await raceHarness(clampOnlyDocument);
      await pumpEditor(tester, h.controller);
      expect(h.store.text, contains('volume: 99'),
          reason: 'fixture setup: the clampable value is on disk');

      // 1. The diagnosis, made at the revision the store then held.
      await openDoctor(tester);
      final staleBase = reportRevision(tester);
      expect(staleBase, h.store.revision,
          reason: 'precondition: the report starts honest — diagnosed at the '
              'revision the store actually holds');
      expect(reportValidity(tester), AisetEditorStrings.doctorInvalid,
          reason: 'precondition: the stale base really is invalid — that is '
              'what a re-diagnosis over the new base must change');
      expect(key('doctor-issue-text:0'), findsOneWidget,
          reason: 'precondition: the stale report has the clamp issue');
      expect(key('doctor-reload-reread'), findsNothing,
          reason: 'precondition: no conflict rung before Apply runs');
      expect(paintedText(tester), isNot(contains(conflictReason)),
          reason: 'precondition: the conflict reason is not painted yet');

      // 2. THE RACE: another window moves the base under the open panel.
      final newBase = await externalCommit(h);
      expect(newBase, isNot(staleBase),
          reason: 'fixture: the external commit really moved the base');

      // THE PREMISE of the finding, asserted rather than assumed: the move is
      // INVISIBLE to the open panel, because `external` notifies nobody
      // (subscriptions live on a service and the memory store declares
      // `changeNotifications: false`). If this ever live-refreshed, the apply
      // below would not be a stale-pair apply and the test would prove nothing.
      expect(reportRevision(tester), staleBase,
          reason: 'precondition: the on-screen report is still the stale one');
      expect(reportValidity(tester), AisetEditorStrings.doctorInvalid,
          reason: 'precondition: the panel has NOT re-read the new base');
      expect(h.controller.snapshot!.sourceRevision, staleBase,
          reason: 'precondition: the controller still sits on the old base');

      // 3. The repair the panel would send, and the user's command.
      await tester.tap(key('doctor-safe-repair'), warnIfMissed: false);
      await settle(tester);
      expect(key('doctor-planned:0'), findsOneWidget,
          reason: 'precondition: a real clamp repair is planned, so Apply '
              'reaches the core\'s delegated write at all');
      await tester.tap(key('doctor-apply'), warnIfMissed: false);
      await drain(tester);

      expect(tester.takeException(), isNull,
          reason: 'a lost CAS race is a REFUSAL VALUE, never a throw through '
              'the tree (§D0)');

      // 4. ACCEPTANCE (a) — THE RUNG. The conflict is NAMED on the outcome
      // line, not buried among the ordinary skip rows.
      expect(key('doctor-outcome'), findsOneWidget,
          reason: 'T4-02: the lost CAS must produce an outcome line, not '
              'only skip rows');
      final outcome = textOf(tester, 'doctor-outcome');
      expect(outcome, contains(AisetErrorCode.revisionConflict),
          reason: 'the line names the stable code (amendment 26); got "$outcome"');
      expect(outcome, contains(AisetEditorStrings.doctorNotApplied),
          reason: 'and says what it means for the document; got "$outcome"');
      expect(outcome, isNot(contains(AisetEditorStrings.doctorAppliedOk)),
          reason: 'a refused batch is never dressed up as a success (§D3/DOC-01)');

      // The recovery affordance renders WITH the line and is ENABLED: it is
      // keyed on `_doctorOutcomeErr`, exactly the field this path left null
      // before the fix. Its presence is what separates the rung from the
      // ordinary-skip rendering; without the detection the panel falls back
      // to the generic "Re-diagnose" line instead.
      expect(key('doctor-reload-reread'), findsOneWidget,
          reason: 'T4-02: the §D3 "Reload & re-diagnose" control must render '
              'for a conflict the core reported as a value');
      expect(
          tester.widget<Semantics>(key('doctor-reload-reread')).properties.label,
          AisetEditorStrings.doctorReloadReread);
      expect(semanticsEnabled(tester, 'doctor-reload-reread'), isTrue,
          reason: 'the recovery is actionable, not a greyed label');
      expect(key('doctor-reread'), findsNothing,
          reason: 'the generic "Re-diagnose" fallback must NOT be what the '
              'conflict renders — the rung replaces it');

      // The skip row keeps the core's verbatim reason (§B's cross-surface
      // wording contract), and it is the CONFLICT reason — proving this
      // refusal is the delegated CAS and not the DOC-01 gate.
      expect(key('doctor-panel-skips'), findsOneWidget);
      expect(textOf(tester, 'doctor-skip-text:0'), contains(conflictReason),
          reason: 'the refused repair names the core\'s own conflict words');
      expect(textOf(tester, 'doctor-skip-text:0'),
          isNot(contains('the document would still be invalid')),
          reason: 'this is the CAS conflict, not the DOC-01 all-or-nothing gate');

      // The conflict report still describes the STALE base: it is the
      // diagnosis the race invalidated, and the panel says so honestly.
      expect(reportRevision(tester), staleBase,
          reason: 'the refused report keeps the revision it was diagnosed at');

      // DOC-01 / IO-04: the refused apply wrote nothing, and specifically
      // did not clamp over the other window's commit.
      expect(h.store.revision, newBase,
          reason: 'the base the other window committed is untouched');
      expect(h.store.text, contains('"$externalValue"'),
          reason: 'and its bytes are byte-for-byte the external commit');
      expect(h.store.text, isNot(contains('volume: 99')),
          reason: 'the stale panel never overwrote the new base');

      // 5. ACCEPTANCE (b) — THE RECOVERY. §D3 recovers a conflict by
      // RE-READING the state the store holds, never by retrying the stale pair.
      await tester.ensureVisible(key('doctor-reload-reread'));
      await tester.tap(key('doctor-reload-reread'), warnIfMissed: false);
      await drain(tester);
      expect(tester.takeException(), isNull);

      // The conflict rung is spent.
      expect(key('doctor-reload-reread'), findsNothing,
          reason: 'the recovery affordance is not a permanent fixture');
      expect(key('doctor-outcome'), findsNothing,
          reason: 'the refused outcome does not survive the reload');

      // THE RECOVERY PIN: the panel re-diagnosed against the NEW BASE and not
      // the stale report. The stale report said INVALID at `staleBase`; only a
      // genuine re-read of the moved store yields the valid report seen
      // here, so the flipped word is the observable proof.
      expect(reportValidity(tester), AisetEditorStrings.doctorValid,
          reason: 'after "Reload & re-diagnose" the panel describes the '
              'revision the store actually holds, where the value is valid');
      expect(reportValidity(tester), isNot(AisetEditorStrings.doctorInvalid),
          reason: 'i.e. the report is NOT the stale one the conflict was about');
      expect(key('doctor-issue-text:0'), findsNothing,
          reason: 'the fresh report has nothing left to repair');
      expect(key('doctor-panel-skips'), findsNothing,
          reason: 'and no conflict row either — the base is current');
      expect(paintedText(tester), isNot(contains(conflictReason)),
          reason: 'the stale conflict wording is gone with the stale report');
      expect(h.controller.snapshot!.sourceRevision, newBase,
          reason: 'the editor itself moved onto the new base');

      // The recovery is a READ: "Reload & re-diagnose" must not write.
      expect(h.store.revision, newBase,
          reason: '"Reload & re-diagnose" is a read, never a write');
      expect(h.store.text, contains('"$externalValue"'));
    });
  });
}

/// The editor's runtime and the external window's runtime over ONE store
/// (see [raceHarness]).
typedef _RaceHarness = ({
  AisetEditorController controller,
  AisetService service,
  AisetService external,
  AisetMemoryStorage store,
});
