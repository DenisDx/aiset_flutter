import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:aiset_flutter/src/widgets/aiset_host_basics.dart'
    show ensureHostBasics;
import 'package:aiset_flutter/src/widgets/import_panel.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_utils/l10n_goldens.dart';
import 'test_utils/render_fixtures.dart';

// Stage-4 slice UI-4a (`proposal_stage4_service_operations.md` §D1,
// `SPEC.md` amendment 12 + `SPEC_.md` amendments 45/49): the Import
// panel and its `AisetImportSourceReader` host seam.
//
// HOW THE PANEL IS REACHED HERE — exactly the UI-3 posture: the tests pump
// the `ImportPanel` widget itself under `ensureHostBasics`, the package's
// own production bare-tree scaffold (amendment 16: Directionality +
// MediaQuery + conditional theme + the chrome `Localizations` scope, NO
// `MaterialApp`). The editor wiring (`importReader` seam →
// `operations-import` entry → the body-slot mount) is the same trio as
// UI-3's; the UI-1 pins (no seam → entry disabled) keep running
// untouched and green.
//
// Conventions copied from the UI-3 export suite (6-pump `settle`, the
// amendment-14 `register -> load -> controller` fixture, the
// `Semantics`-key enablement read) and from UI-2b: a COMMIT gets
// the 12-cycle drain (`settleCommit`) — that bound exists because
// of a real under-settle incident, and a commit chains
// `importDocument(dryRun: false)` + the fire-and-forget
// `controller.reload()` on top of the read chain.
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

  /// The commit-bound drain at UI2b-02's 12-cycle bound.
  Future<void> settleCommit(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
    }
  }

  String textOf(WidgetTester tester, String keyName) =>
      tester.widget<Text>(key(keyName)).data!;

  String textUnder(WidgetTester tester, String keyName) => tester
      .widget<Text>(
          find.descendant(of: key(keyName), matching: find.byType(Text)))
      .data!;

  bool? semanticsEnabled(WidgetTester tester, String keyName) =>
      tester.widget<Semantics>(key(keyName)).properties.enabled;

  bool? semanticsSelected(WidgetTester tester, String keyName) =>
      tester.widget<Semantics>(key(keyName)).properties.selected;

  /// The merged-candidate buffer the panel shows read-only
  /// (the `import-candidate-body` `EditableText`). The review opens
  /// with it COLLAPSED (`proposal_1.md` row 3), so a test that reads it
  /// must reveal it first (see [showDetails]).
  String candidateText(WidgetTester tester) =>
      tester.widget<EditableText>(key('import-candidate-body')).controller.text;

  /// Reveals the raw-JSON candidate through the labeled **Show
  /// details** control (row 3) and settles, so a later [candidateText] read
  /// works. Pure view action: it re-runs nothing and
  /// leaves the settled preview in place.
  Future<void> showDetails(WidgetTester tester) async {
    await tester.ensureVisible(key('import-show-details-toggle'));
    await tester.tap(key('import-show-details-toggle'), warnIfMissed: false);
    await settle(tester);
  }

  /// The stored document of the fixtures: [kSixLeafDocument] plus a value
  /// for the declared-but-absent `extra`, so an incoming copy with a
  /// different `extra` is a real scalar collision the merge
  /// `preference` decides (probe-verified against the live core:
  /// `base` keeps the stored value and answers an EMPTY diff,
  /// `update` takes the incoming one and answers `/extra changed`).
  String docWith(String extraValue) => kSixLeafDocument.replaceFirst(
      'profiles: { p1: 2 },', 'extra: "$extraValue",\n  profiles: { p1: 2 },');

  /// The harness: TWO services over ONE memory store — the core's own
  /// deterministic-race shape (`import_merge_test.dart`'s
  /// winner/loser pair) — so UI4a-04 can land a real external
  /// `applyOperations` between the panel's review and its commit. The
  /// controller runs on `service`; `external` shares its store but not
  /// its cached revision.
  Future<_Harness> harness(String document, {Principal? actor}) async {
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
      principal: actor ?? Principal.demo(),
      snapshot: await service.load('cfg', principal: Principal.demo()),
    );
    return _Harness(store, service, external, controller);
  }

  /// The external writer of UI4a-04 part B: a real `applyOperations`
  /// through the SECOND service over the SAME store, exactly like a
  /// concurrent process. Returns the revision the store now holds.
  Future<String> externalSet(_Harness h) async {
    final snap = await h.external.load('cfg', principal: Principal.demo());
    final write = await h.external.applyOperations(
      'cfg',
      const [
        AisetOperation(
          kind: AisetOperationKind.set,
          path: '/extra',
          valueText: '"ext-9"',
        ),
      ],
      expected:
          RevisionPair(source: snap.sourceRevision, descriptor: snap.descriptorRevision),
      principal: Principal.demo(),
    );
    expect(write.stored, isTrue, reason: '${write.failure}');
    expect(h.store.text, contains('"ext-9"'),
        reason: 'fixture: the external write landed on the shared store');
    return write.revision;
  }

  /// The presentation `ui-r4b` gives the body.
  ///
  /// DERIVATION (`proposal_ui_update1.md` §9/§10, ruling `UIR4-F1`): §9 says
  /// the Import panel is PRESENTED through the §2 seam, so `ImportPanel` is now
  /// the BODY and the scaffold (title, bounded scroll, `panelClose`
  /// affordance) belongs to the presenter. The seam's INLINE path
  /// (`chrome_presentation.dart:903`) is literally
  /// `AisetEditorPanel(titleText, hintText, body, onClose)` with the SAME
  /// arguments the panel used to pass itself, so a direct-pump suite is the
  /// presenter and this is that same call: the `panel-title` and
  /// `panel-close` assertions below are unchanged in what they prove. The
  /// panel's own `onClose` stays: it is the IO-06 cancel CHANNEL
  /// (`_read` fires it), not a button.
  Widget present(Widget body, {required VoidCallback onClose}) =>
      AisetEditorPanel(
        titleText: AisetEditorStrings.importTitle,
        visible: true,
        body: body,
        onClose: onClose,
      );

  Future<void> pumpPanel(WidgetTester tester, Widget panel) async {
    tester.view.physicalSize = const Size(1200, 8000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    // Tear down any panel pumped earlier in the SAME test first: a
    // second `pumpWidget` of a same-type keyless `ImportPanel`
    // at the same slot would REUSE the old `State` (and its
    // stale `_phase`) instead of re-running `initState`. Pumping an
    // empty tree disposes it, so each panel below starts clean.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(panel);
    await tester.pump();
  }

  /// Mounts the panel over [h] with a fake reader answering
  /// [text]/[displayName] and settles the §D1 `reading → reviewing` chain
  /// down to a settled preview.
  Future<void> openImport(
    WidgetTester tester,
    _Harness h, {
    required String text,
    String? displayName = 'incoming.json5',
  }) async {
    await pumpPanel(
      tester,
      ensureHostBasics(present(
        ImportPanel(
          controller: h.controller,
          reader: () async =>
              AisetImportSourceResult(text: text, displayName: displayName),
          onClose: () {},
        ),
        onClose: () {},
      )),
    );
    await settle(tester);
    expect(key('import-panel'), findsOneWidget,
        reason: 'precondition: the review body is rendered');
    expect(key('import-previewing'), findsNothing,
        reason: 'precondition: the dry-run preview has settled');
  }

  group('the Import panel (UI-4a §D1)', () {
    testWidgets('UI4a-01: a null reader reply is the IO-06 cancel (paints '
        'nothing, touches nothing, closes once); a valid source settles into '
        'the review chrome — source label, merge note, flag rows with '
        'the §49.5 defaults, empty diff, candidate — and the §49.4 '
        'confirmation names the active (arrayMode, preserve) pair verbatim',
        (tester) async {
      final h = await harness(docWith('old'));

      // -- Block 1: the IO-06 cancel. A null reply is the user
      // cancelling the host's picker: NOT an error — no status line, no
      // state touched — and the panel reports it by asking its owner to
      // close.
      var closes = 0;
      await pumpPanel(
        tester,
        ensureHostBasics(present(
          ImportPanel(
            controller: h.controller,
            reader: () async => null,
            onClose: () => closes++,
          ),
          onClose: () => closes++,
        )),
      );
      await settle(tester);
      expect(closes, 1,
          reason: 'the cancel is reported through onClose exactly once');
      expect(key('import-panel'), findsNothing,
          reason: 'IO-06: a cancel paints NO panel body at all');
      expect(key('import-refused'), findsNothing,
          reason: 'a cancel is not a refusal: no status error renders');
      expect(key('import-reading'), findsNothing);
      expect(key('import-previewing'), findsNothing);
      expect(h.store.text, docWith('old'),
          reason: 'the cancel touched neither the store nor the document');
      expect(tester.takeException(), isNull,
          reason: 'and it raised no exception');

      // -- Block 2: the settled review of a valid source. This incoming
      // copy simply lacks `extra`, which the base-preference
      // merge never drops, so the diff is empty and every fixed review
      // row must be on screen.
      await pumpPanel(
        tester,
        ensureHostBasics(present(
          ImportPanel(
            controller: h.controller,
            reader: () async => AisetImportSourceResult(
                text: kSixLeafDocument, displayName: 'picked.json5'),
            onClose: () {},
          ),
          onClose: () {},
        )),
      );
      await settle(tester);

      // The busy lines are gone once the preview has settled (§D1: the
      // review body appears ONLY with a settled preview).
      expect(key('import-reading'), findsNothing,
          reason: 'the reading phase has settled');
      expect(key('import-previewing'), findsNothing,
          reason: 'the dry-run preview has answered');

      // The scaffold and the fixed §D1 rows, each with its golden chrome.
      expect(textOf(tester, 'panel-title'), AisetEditorStrings.importTitle,
          reason: 'the shared scaffold carries the `importTitle` (§D0)');
      expect(textOf(tester, 'import-source'),
          '${AisetEditorStrings.importSourceLabel}: picked.json5',
          reason: 'the displayName renders as a LABEL row (§D1)');
      expect(textOf(tester, 'import-merge-note'),
          AisetEditorStrings.importMergeNote,
          reason: 'the merge-only scope note is fixed chrome (§D1: '
              'replacement import is not offered here)');
      expect(textUnder(tester, 'import-flags-title'),
          AisetEditorStrings.importFlagsTitle);
      expect(textUnder(tester, 'import-diff-title'),
          AisetEditorStrings.importDiffTitle);
      // `proposal_1.md` row 3: the raw JSON candidate is COLLAPSED
      // by default, so neither its head nor its body is on the review's
      // first screen.
      expect(key('import-candidate-title'), findsNothing,
          reason: 'row 3: the raw-candidate section is behind Show details');
      expect(key('import-candidate-body'), findsNothing,
          reason: 'and the raw merged text itself is not painted yet');
      expect(key('import-candidate-hidden'), findsNothing,
          reason: 'the withheld-text line is part of the same collapsed section');

      // The empty diff of a source that decides nothing.
      expect(textOf(tester, 'import-diff-empty'),
          AisetEditorStrings.importDiffEmpty,
          reason: 'the empty diff renders the line, not rows (§D1)');
      expect(key('import-diff-row-0'), findsNothing);

      // Revealing the details puts the candidate section back on screen — the
      // SAME two assertions this test made when the body was always expanded.
      await showDetails(tester);
      expect(textUnder(tester, 'import-candidate-title'),
          AisetEditorStrings.importCandidateTitle);
      expect(key('import-candidate-hidden'), findsNothing,
          reason: 'a permitted actor reads the candidate back');

      // The default flag display (§49.5's defaults): base / replace /
      // loaded / off, read through the chips' `selected` semantics.
      for (final active in const [
        'import-flag-chip-preference-base',
        'import-flag-chip-arrayMode-replace',
        'import-flag-chip-loadPreference-loaded',
        'import-flag-chip-preserve-off',
      ]) {
        expect(semanticsSelected(tester, active), isTrue,
            reason: '$active is the default value of its flag');
      }
      for (final inactive in const [
        'import-flag-chip-preference-update',
        'import-flag-chip-arrayMode-both',
        'import-flag-chip-arrayMode-object',
        'import-flag-chip-loadPreference-existing',
        'import-flag-chip-preserve-on',
      ]) {
        expect(semanticsSelected(tester, inactive), isFalse,
            reason: '$inactive is not selected by default');
      }

      // The §49.4 UI obligation: the confirmation names the ACTIVE
      // `(arrayMode, preserveLocalSecrets)` combination verbatim — the
      // core enum's own wire label and the chrome on/off word.
      expect(
          textUnder(tester, 'import-confirm'),
          '${AisetEditorStrings.importArrayModeLabel} = '
              '${ArrayMergeMode.replace.label}; '
              '${AisetEditorStrings.importPreserveLabel} = '
              '${AisetEditorStrings.importValueOff}',
          reason: 'the confirmation states the exact pair the commit will '
              'run with (§49.4)');

      // The commit offer: a fully-permitted demo actor over a valid
      // preview gets an ENABLED button carrying the `hintImport`
      // semantics, and no permission hint is painted.
      expect(semanticsEnabled(tester, 'import-commit-button'), isTrue,
          reason: 'valid preview + canWrite ⇒ the commit is offered (§D1)');
      expect(
          tester.widget<Semantics>(key('import-commit-button')).properties.label,
          AisetEditorStrings.hintImport);
      expect(key('import-permission-hint'), findsNothing,
          reason: 'a permitted actor sees no missing-permission line');
      expect(tester.takeException(), isNull);
    });

    testWidgets('UI4a-02: every flag change re-runs the dry-run preview — '
        'flipping the merge preference re-renders the '
        'CANDIDATE and the DIFF for the new flag set (base keeps the stored '
        '"old" with an empty diff; update takes the incoming "new" and '
        'reports `/extra changed`), and the preserve flip re-previews with '
        'the §49.4 confirmation naming the new pair (§D1)', (tester) async {
      final h = await harness(docWith('old'));
      await openImport(tester, h, text: docWith('new'));
      // The candidate reads in this test all happen with the raw
      // JSON REVEALED (row 3 collapses it by default).
      await showDetails(tester);

      // Default preference = base: the STORED value wins the collision —
      // the candidate carries "old", and because base reproduces the
      // stored document the diff is EMPTY (probe-verified core
      // behavior, not a UI guess).
      expect(candidateText(tester), contains('"old"'),
          reason: 'the base preview keeps the stored value');
      expect(candidateText(tester), isNot(contains('"new"')),
          reason: 'and does not carry the incoming one');
      expect(key('import-diff-empty'), findsOneWidget,
          reason: 'a base preview that changes nothing answers the empty diff');
      expect(semanticsEnabled(tester, 'import-commit-button'), isTrue,
          reason: 'a valid preview + write permission enables the commit');

      // Flip preference → update. ONLY a real re-preview produces the
      // next observations together: the candidate switches to the
      // INCOMING value (a handler that merely re-stamped local state
      // would keep showing "old"), AND the diff section switches from
      // the empty line to the `/extra changed` row (a UI-local flag
      // could not conjure the core's diff).
      await tester.ensureVisible(key('import-flag-chip-preference-update'));
      await tester.tap(key('import-flag-chip-preference-update'),
          warnIfMissed: false);
      await settle(tester);
      expect(candidateText(tester), contains('"new"'),
          reason: 'the update preview takes the incoming value');
      expect(candidateText(tester), isNot(contains('"old"')),
          reason: 'the base value is gone — the dry run REALLY re-ran under '
              'the new flag set');
      expect(key('import-diff-empty'), findsNothing,
          reason: 'the old empty-diff answer is dropped with the old preview');
      expect(textOf(tester, 'import-diff-row-0'), contains('/extra'),
          reason: 'the fresh preview reports the pointer it decided (§4a: '
              'pointers only)');
      expect(textOf(tester, 'import-diff-row-0'),
          contains(AisetEditorStrings.importDiffChanged));
      expect(semanticsEnabled(tester, 'import-commit-button'), isTrue,
          reason: 'the fresh valid preview re-arms the commit offer');

      // Flip preserve → on. The demo actor holds readSecret, so the
      // §49.4 gate passes and the re-preview settles valid — and the
      // confirmation line now names the NEW pair verbatim (§49.4: a user
      // is never told a preserved import ran with the flag off, or the
      // reverse).
      await tester.ensureVisible(key('import-flag-chip-preserve-on'));
      await tester.tap(key('import-flag-chip-preserve-on'),
          warnIfMissed: false);
      await settle(tester);
      expect(semanticsSelected(tester, 'import-flag-chip-preserve-on'), isTrue,
          reason: 'the preserve chip is the selected value now');
      expect(
          textUnder(tester, 'import-confirm'),
          '${AisetEditorStrings.importArrayModeLabel} = '
              '${ArrayMergeMode.replace.label}; '
              '${AisetEditorStrings.importPreserveLabel} = '
              '${AisetEditorStrings.importValueOn}',
          reason: 'the §49.4 confirmation tracks the live flag state');
      expect(key('import-previewing'), findsNothing,
          reason: 'the preserve re-preview settled');
      expect(semanticsEnabled(tester, 'import-commit-button'), isTrue);
      expect(key('import-permission-hint'), findsNothing,
          reason: 'this actor may both write and read secrets');
      // The preview is the ONLY thing the button is gated on: nothing was
      // staged or applied across the whole flag ride (IO-01/IO-05).
      expect(h.controller.stagedOperations, isEmpty,
          reason: 'the panel never stages operations');
      expect(h.store.text, docWith('old'),
          reason: 'and the store is untouched until the commit runs');
      expect(tester.takeException(), isNull);
    });

    testWidgets('UI4a-03: a validate-only principal (no settings_write) '
        'gets a VALID preview but a DISABLED commit with the visible '
        '`importPermissionHint` line, and tapping the disabled command is a '
        'pure no-op — no throw, nothing staged, nothing stored '
        '(§D0/HUI-09: advisory enablement is chrome only)', (tester) async {
      final noWrite = Principal('validate-only', const {
        AisetPermission.readEffective,
        AisetPermission.readSource,
        AisetPermission.validate,
      });
      expect(noWrite.has(AisetPermission.validate), isTrue,
          reason: 'precondition: the dry-run gate is held');
      expect(noWrite.has(AisetPermission.write), isFalse,
          reason: 'precondition: the commit gate is NOT held');

      final h = await harness(docWith('old'), actor: noWrite);
      await openImport(tester, h, text: docWith('new'), displayName: null);
      expect(key('import-source'), findsNothing,
          reason: 'a host that shares no label gets NO source row (§D1: the '
              'library displays no path)');

      // The preview itself is valid — the dry-run gate is `validate`,
      // which this principal holds — so the review body renders with
      // the candidate (revealed: row 3 collapses it by default).
      await showDetails(tester);
      expect(candidateText(tester), contains('"old"'),
          reason: 'the base preview settled valid for this actor');
      expect(semanticsEnabled(tester, 'import-commit-button'), isFalse,
          reason: 'a principal without settings_write is never offered a '
              'commit (§D1: the commit gate includes canWrite)');
      expect(textOf(tester, 'import-permission-hint'),
          AisetEditorStrings.importPermissionHint,
          reason: 'the disabled control explains itself with a VISIBLE line '
              '(amendment 40, not a tooltip)');

      // Tapping the disabled command does NOTHING at all: its
      // GestureDetector has literally no callback.
      await tester.ensureVisible(key('import-commit-button'));
      await tester.tap(key('import-commit-button'), warnIfMissed: false);
      await settleCommit(tester);
      expect(tester.takeException(), isNull,
          reason: 'a disabled tap never throws (§D0)');
      expect(key('import-done'), findsNothing,
          reason: 'nothing was committed');
      expect(key('import-committing'), findsNothing,
          reason: 'the commit was never even entered');
      expect(h.controller.stagedOperations, isEmpty,
          reason: 'and no operation was staged behind the disabled button');
      expect(h.store.text, docWith('old'),
          reason: 'the stored document is byte-identical');
      expect(semanticsEnabled(tester, 'import-commit-button'), isFalse,
          reason: 'the review stays on screen with the commit still disabled');
    });

    testWidgets('UI4a-04: a commit stores the merged candidate, reports '
        '`importDone` and refreshes the editor through the controller '
        'reload; part B — an EXTERNAL applyOperations between review and '
        'commit surfaces the core\'s REVISION_CONFLICT value: the stale '
        'rung offers Reload & review again with NO auto-retry, nothing '
        'is overwritten, and the reload re-previews the KEPT source against '
        'the fresh revision (§D1 states 3/4, amendment 8, APP-01)',
        (tester) async {
      // -- Part A: the honest happy path. ------------------------------------
      final hA = await harness(docWith('old'));
      final revisionBefore = hA.controller.snapshot!.sourceRevision;
      await openImport(tester, hA, text: docWith('new'));

      // Choose `update` so the committed candidate observably
      // carries the incoming value, then commit.
      await tester.ensureVisible(key('import-flag-chip-preference-update'));
      await tester.tap(key('import-flag-chip-preference-update'),
          warnIfMissed: false);
      await settle(tester);
      await tester.ensureVisible(key('import-commit-button'));
      await tester.tap(key('import-commit-button'), warnIfMissed: false);
      await settleCommit(tester);

      expect(tester.takeException(), isNull);
      expect(textOf(tester, 'import-done'), AisetEditorStrings.importDone,
          reason: 'a stored commit says so (§D1 state 4)');
      expect(key('import-apply-failed'), findsNothing,
          reason: 'this write applied cleanly — no APP-01 line');
      expect(hA.store.text, contains('"new"'),
          reason: 'the merged candidate reached the store');
      expect(hA.store.text, isNot(contains('"old"')),
          reason: 'and it carries the update-preference winner');
      // The reload affordance ran: the controller now sits on the
      // revision the import produced, NOT the pre-commit one.
      expect(hA.controller.snapshot!.sourceRevision, isNot(revisionBefore),
          reason: 'a stored import refreshes the editor via reload (§D1 '
              'state 4, amendment 8)');

      // -- Part B: the stale review. -----------------------------------------
      // A FRESH store/panel: settle a valid preview, land a real external
      // write through the second service over the SAME store,
      // then commit — the core re-checks under the write gate and answers
      // REVISION_CONFLICT as a value (the panel passes no CAS pair; CAS is
      // the core's).
      final hB = await harness(docWith('old'));
      final revisionB = hB.controller.snapshot!.sourceRevision;
      await openImport(tester, hB, text: docWith('new'));
      expect(key('import-commit-button'), findsOneWidget,
          reason: 'precondition: part B starts from a settled valid review');

      // The external move. The panel still holds the review made against
      // the revision this write replaces.
      final revisionMoved = await externalSet(hB);
      expect(revisionMoved, isNot(revisionB),
          reason: 'fixture: the store really moved underneath the review');

      await tester.ensureVisible(key('import-commit-button'));
      await tester.tap(key('import-commit-button'), warnIfMissed: false);
      await settleCommit(tester);

      // The §D1 STALE rung: the refusal with its stable code, the stale
      // line, the reload offer — and NOT a done line. Nothing was
      // overwritten, and the picked source stays in the buffer.
      expect(tester.takeException(), isNull,
          reason: 'a REVISION_CONFLICT value never throws into the tree (§D0)');
      expect(
          textOf(tester, 'import-refused'),
          contains('${AisetEditorStrings.importRefused}: '
              '${AisetErrorCode.revisionConflict}'),
          reason: 'the refusal names the core\'s stable code (amendment 26)');
      expect(textOf(tester, 'import-stale-review'),
          AisetEditorStrings.importStaleReview,
          reason: 'the document changed while you reviewed; nothing was '
              'overwritten (§D1 state 3)');
      expect(key('import-reload-review'), findsOneWidget,
          reason: 'the stale rung offers reload & review again');
      expect(key('import-done'), findsNothing,
          reason: 'the losing import stored nothing');
      expect(hB.store.text, contains('"ext-9"'),
          reason: 'the external write stands untouched');
      expect(hB.store.text, isNot(contains('"new"')),
          reason: 'the panel\'s candidate never reached the store');

      // NO automatic retry: the rung just sits there (amendment 8 —
      // there is no re-commit anywhere and none fires behind the
      // refusal).
      await settleCommit(tester);
      expect(key('import-done'), findsNothing,
          reason: 'no hidden re-commit fired behind the refusal');
      expect(key('import-reload-review'), findsOneWidget);

      // Reload & review again: the controller reloads onto the fresh
      // revision and the SAME kept source re-previews against it — back
      // to a settled review body with the commit re-armed.
      await tester.ensureVisible(key('import-reload-review'));
      await tester.tap(key('import-reload-review'), warnIfMissed: false);
      await settleCommit(tester);

      expect(key('import-panel'), findsOneWidget,
          reason: 'the reload re-entered the review');
      expect(key('import-stale-review'), findsNothing,
          reason: 'the stale rung is gone with the fresh preview');
      expect(key('import-previewing'), findsNothing,
          reason: 'the re-preview settled against the fresh revision');
      expect(hB.controller.snapshot!.sourceRevision, revisionMoved,
          reason: 'the reload adopted the revision the external write '
              'produced');
      expect(semanticsEnabled(tester, 'import-commit-button'), isTrue,
          reason: 'the fresh preview re-arms the commit offer (§D1: review '
              'again, never auto-commit)');
      expect(hB.controller.stagedOperations, isEmpty,
          reason: 'the whole stale cycle staged nothing');
      expect(tester.takeException(), isNull);
    });

    testWidgets('UI4a-05: an incoming source that fails descriptor validation '
        'is a refusal that STILL shows what was invalid '
        '(finding T4-04, §D1 state 2): the stable code plus the validation '
        'issue rows, no armed commit, storage untouched', (tester) async {
      // A valid STORED document; the reader hands back a copy whose
      // `/ui/volume` is 99, past the descriptor's `maximum: 10`.
      final h = await harness(kSixLeafDocument);
      final revisionBefore = h.controller.snapshot!.sourceRevision;
      final invalidIncoming =
          kSixLeafDocument.replaceFirst('volume: 0', 'volume: 99');

      // The preview runs, the core refuses it with
      // VALIDATION_ERROR, and the panel settles into the refusal rung.
      await openImport(tester, h, text: invalidIncoming);

      expect(tester.takeException(), isNull,
          reason: 'a validation refusal is a value, never a throw (§D0)');
      expect(
          textOf(tester, 'import-refused'),
          contains('${AisetEditorStrings.importRefused}: '
              '${AisetErrorCode.validationError}'),
          reason: 'the refusal names the stable code (amendment 26)');

      // The DECISIVE part of T4-04: the issues the core reported are
      // rendered, not dropped. The invalid field's pointer must
      // appear, so the user sees WHAT was wrong.
      expect(key('import-issue-0'), findsOneWidget,
          reason: '§D1 state 2: the refusal carries the validation issue list');
      expect(textOf(tester, 'import-issue-0'), contains('/ui/volume'),
          reason: 'the issue row names the offending pointer (core data, '
              'values-free)');

      // A refused preview NEVER offers a commit (§D1: only a
      // valid settled preview arms it).
      expect(key('import-commit-button'), findsNothing,
          reason: 'an invalid preview cannot be committed');

      // IO-04: neither the current source nor any stored bytes moved.
      expect(h.store.text, isNot(contains('volume: 99')),
          reason: 'the invalid source was never stored');
      expect(h.controller.snapshot!.sourceRevision, revisionBefore,
          reason: 'the refusal left the editor on its old revision');
    });
  });
}

/// The two-services-over-one-store fixture pair (see `harness`).
class _Harness {
  const _Harness(this.store, this.service, this.external, this.controller);

  /// The single shared memory store.
  final AisetMemoryStorage store;

  /// The service the controller (and the panel) runs on.
  final AisetService service;

  /// The second service over the same store: the external writer.
  final AisetService external;

  /// The editor controller under test.
  final AisetEditorController controller;
}
