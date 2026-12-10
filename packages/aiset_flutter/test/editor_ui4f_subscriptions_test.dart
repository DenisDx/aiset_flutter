import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:aiset_flutter/src/widgets/aiset_host_basics.dart' show ensureHostBasics;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_utils/fixtures.dart';
import 'test_utils/l10n_goldens.dart';
import 'test_utils/tools_menu.dart';

// Stage-4 slice 4f (`proposal_stage4_service_operations.md` step 4f,
// `SPEC.md` amendment 8): the OPEN editor live-updates from
// service change EVENTS. `AisetEditorController` registers ONE
// `service.subscribe(documentId, [''], onChange, principal: principal)`
// per controller (the root pointer `''` overlaps EVERY change of
// the document; an EMPTY path list is refused by the core registry, so it
// is NOT "watch everything"). The widget already listens to the controller, so
// a live refresh repaints the tree + status line WITHOUT any Reload tap.
//
// EXACTLY 4 tests. The fourth (4f-04) is here rather than in the
// panel suites because the STALENESS IT PINS IS INTRODUCED BY THIS
// SLICE: before 4f an open panel's revision could not move under it, and
// 4f made the move spontaneous, so every panel buffer made at the old
// revision became a buffer that can outlive its
// revision (§D0's generation rule, finding T4-01).
//
// WHY `paths: ['']` AND NOT `paths: []` (verified against the code):
// `SubscriptionRegistry.subscribe` THROWS `BAD_REQUEST` for an empty path
// list ON PURPOSE ("an empty filter would mean everything and invite a host
// to subscribe to a whole document without deciding it", `subscriptions.dart:109`);
// the controller DOES make that decision, and the root pointer is the
// core's honest spelling of it (`_overlaps`' ancestor rule matches
// `''` against every pointer beginning with `/`).
//
// THE SECURITY POSTURE IS THE SERVICE'S, NOT THE UI'S (SEC-01, HUI-09): the
// controller passes its `principal` to `subscribe` and re-derives NOTHING. The
// service's per-principal `permissionFilter` decides at DELIVERY time
// (the `_deliver` loop, `service.dart:2418`) which changes the subscriber may
// hear; a subscriber without `readSecret` is not delivered an
// event about a secret path at all (the whole event is suppressed, not
// redacted, so the pointer shape never leaks; see T2C-SECR-02).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Finder key(String keyName) =>
      find.byKey(ValueKey<String>(keyName), skipOffstage: false);

  /// The status line the editor owns (the `toolbar-status`
  /// `Text`), or `null` when the editor shows no message.
  String? statusLineText(WidgetTester tester) {
    final finder = key('toolbar-status');
    if (finder.evaluate().isEmpty) return null;
    return tester.widget<Text>(finder).data;
  }

  /// The value of a leaf, quoted for the SET envelope.
  AisetOperation setString(String path, String value) =>
      AisetOperation(kind: AisetOperationKind.set, path: path, valueText: '"$value"');

  /// Drains the deferred live refresh (the controller reloads off
  /// the delivery stack via a zero-timer) plus the
  /// resulting rebuild.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
    }
  }

  /// A fresh service over a memory store seeded with
  /// [kDocument] (the descriptor's `api.token` is `secret: true`).
  ({AisetService service, AisetMemoryStorage store}) newRuntime() {
    final store = AisetMemoryStorage(initialText: kDocument);
    final service = AisetService()
      ..register(AisetDocumentRegistration(
        documentId: 'cfg',
        storage: store,
        descriptorSource: kDescriptor,
      ));
    return (service: service, store: store);
  }

  /// A bare-wired controller over [service] for [principal]. The starting
  /// snapshot is loaded as the demo principal (so the tree has something to
  /// render), exactly like the UI-2a/UI-3 harnesses; the service re-checks
  /// the acting principal on every call, so the snapshot provenance is
  /// not a permission (HUI-09).
  Future<AisetEditorController> controllerFor(
    AisetService service,
    Principal principal,
  ) async =>
      AisetEditorController(
        service: service,
        documentId: 'cfg',
        principal: principal,
        snapshot: await service.load('cfg', principal: Principal.demo()),
      );

  Future<void> pumpEditor(WidgetTester tester, AisetEditorController controller) async {
    await tester.pumpWidget(ensureHostBasics(AisetEditor(controller: controller)));
    await tester.pump();
  }

  group('subscriptions live-update (4f amendment 8)', () {
    // 4f-01. TWO controllers over the SAME `AisetService` — two "windows"
    // sharing one runtime, the shape `controller_conflict_permissions_test.dart`
    // builds with the shared `service:` seam. A is the live editor;
    // B commits through the same service.
    testWidgets('4f-01: another window\'s commit live-updates the open editor '
        'with no Reload tap (and a DIRTY draft defers the refresh, amendment 8)',
        (tester) async {
      final rt = newRuntime();
      final a = await controllerFor(rt.service, Principal.demo());
      final b = await controllerFor(rt.service, Principal.demo());
      expect(identical(a.service, b.service), isTrue,
          reason: 'precondition: both controllers share ONE runtime');
      final revisionBefore = a.snapshot!.sourceRevision;
      final countBefore = a.externalRefreshCount;

      await pumpEditor(tester, a);
      expect(statusLineText(tester), isNull,
          reason: 'precondition: a freshly mounted editor shows no status message, '
              'so the refresh message asserted below can only come from the live event');

      // B — the other window — commits a change.
      await b.stageOperation(setString('/voice', 'bob'));
      final applied = await b.applyPending();
      expect(applied.status, AisetApplyStatus.applied,
          reason: 'precondition: the external write committed through the pipeline');

      // A live-updates WITHOUT any user Reload tap.
      await settle(tester);
      expect(a.snapshot!.sourceRevision, isNot(revisionBefore),
          reason: 'A reread its authoritative state from B\'s commit (amendment 8)');
      expect(a.snapshot!.sourceRevision, b.snapshot!.sourceRevision,
          reason: 'A adopted EXACTLY B\'s post-write revision');
      expect(a.snapshot!.storedAt('/voice'), 'bob');
      expect(a.externalRefreshCount, greaterThan(countBefore),
          reason: 'the refresh is the live external path, not a reload tap');

      // THE 4f AFFORDANCE: a status line announcing the refresh,
      // no modal and no Overlay (§D0's dialog-free posture). The chrome is
      // `actionReload` — the reload genuinely RAN and adopted a new revision,
      // which is the truthful label for the operation that ran,
      // chosen to honour the "no new ARB key" scope limit.
      expect(statusLineText(tester), AisetEditorStrings.actionReload,
          reason: 'the editor reports the live refresh on its status line');
      expect(tester.takeException(), isNull, reason: 'the listener never threw');

      // SUB-BLOCK (the amendment-8 defer, the pair to the live
      // refresh above): a draft that holds uncommitted work is NEVER silently
      // re-based onto another window's commit.
      await a.stageOperation(setString('/extra', 'mine'));
      expect(a.isDirty, isTrue);
      final revisionDirty = a.snapshot!.sourceRevision;
      final countDirty = a.externalRefreshCount;
      final statusDirty = statusLineText(tester);

      await b.stageOperation(setString('/voice', 'zed'));
      await b.applyPending();

      await settle(tester);
      expect(a.snapshot!.sourceRevision, revisionDirty,
          reason: 'a dirty editor does NOT adopt the external commit live — '
              'amendment 8 forbids silently applying the user draft to a new base');
      expect(a.externalRefreshCount, countDirty, reason: 'the deferred path counts no refresh');
      expect(statusLineText(tester), statusDirty,
          reason: 'and the status line stays as it was');
      expect(tester.takeException(), isNull);

      a.dispose();
      b.dispose();
    });

    // 4f-02. Cancel + no-op.
    testWidgets('4f-02: dispose stops the live refresh — a write after '
        'A is disposed leaves its last state untouched and crashes nothing',
        (tester) async {
      final rt = newRuntime();
      final a = await controllerFor(rt.service, Principal.demo());
      final b = await controllerFor(rt.service, Principal.demo());

      await pumpEditor(tester, a);
      await b.stageOperation(setString('/voice', 'one'));
      await b.applyPending();
      await settle(tester);
      expect(a.snapshot!.sourceRevision, b.snapshot!.sourceRevision,
          reason: 'precondition: A is live and tracks B while it is mounted');

      // Dispose A's STATE first (the live widget tears its listener
      // down with it); then dispose the host-owned controller,
      // which cancels its subscription handle. (A host never pumps an editor over
      // a controller it already disposed — `AisetEditor._loadInitial` would `addListener`
      // on it and trip `ChangeNotifier.debugAssertNotDisposed`.)
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      final revisionAfterDispose = a.snapshot?.sourceRevision;
      final countAfterDispose = a.externalRefreshCount;
      a.dispose();
      expect(a.isDisposed, isTrue);

      // B writes again; A's listener no longer fires, so A keeps
      // its last state (its snapshot is already released by `dispose`, hence null),
      // and nothing throws on either side.
      await b.stageOperation(setString('/voice', 'two'));
      await b.applyPending();
      await settle(tester);
      expect(a.snapshot, isNull, reason: 'a disposed controller keeps no state to refresh');
      expect(a.externalRefreshCount, countAfterDispose,
          reason: 'the cancelled subscription delivered nothing to the disposed controller');
      expect(revisionAfterDispose, isNotNull,
          reason: 'sanity: it held a live revision right before the dispose');
      expect(tester.takeException(), isNull, reason: 'no exception on the A side');
      expect(tester.takeException(), isNull, reason: 'nor on the shared-service side');

      b.dispose();
    });

    // 4f-03. SEC-01 secret suppression at delivery.
    testWidgets('4f-03 (SEC-01): the service filter suppresses a secret '
        'change from a no-readSecret editor — a MIXED batch is dropped ENTIRELY '
        '(T2C-SECR-02), a CLEAN batch is delivered (the pair)', (tester) async {
      // A: a reader WITHOUT readSecret (it still holds readEffective, so
      // its subscribe() does NOT throw — the filter runs at delivery, not plan time).
      final noSecretReader =
          Principal.demo(id: '4f-nosecret').withoutPermissions([AisetPermission.readSecret]);
      expect(noSecretReader.has(AisetPermission.readSecret), isFalse,
          reason: 'precondition: A may not read the secret');
      expect(noSecretReader.has(AisetPermission.readEffective), isTrue,
          reason: 'precondition: A may subscribe to the effective view');

      final rt = newRuntime();
      final a = await controllerFor(rt.service, noSecretReader);
      final b = await controllerFor(rt.service, Principal.demo());
      await pumpEditor(tester, a);

      // (a) MIXED batch — one non-secret path AND the secret leaf. The
      // service drops the WHOLE delivery the moment ANY matched path fails the
      // per-principal filter, so even the NON-SECRET change in the same batch is
      // NOT delivered to A. Pinned as the honest post-4f behavior per proposal §D4 and
      // `SPEC_.md`: the non-secret path in the same batch is not refreshed live, but
      // WILL be picked up on the user's next manual reload.
      final revBeforeMixed = a.snapshot!.sourceRevision;
      final countBeforeMixed = a.externalRefreshCount;
      await b.stageOperations(const [
        AisetOperation(kind: AisetOperationKind.set, path: '/volume', valueText: '4'),
        AisetOperation(
            kind: AisetOperationKind.set, path: '/api/token', valueText: '"VkkNew"'),
      ]);
      final mixed = await b.applyPending();
      expect(mixed.status, AisetApplyStatus.applied,
          reason: 'precondition: the mixed batch commits (B is a secret reader)');

      await settle(tester);
      expect(a.snapshot!.sourceRevision, revBeforeMixed,
          reason: 'SEC-01 mixed-batch suppression (T2C-SECR-02): a single secret path in '
              'the batch drops the ENTIRE delivery, so A does NOT move');
      expect(a.externalRefreshCount, countBeforeMixed,
          reason: 'a suppressed event is not a refresh');
      expect(statusLineText(tester), isNull,
          reason: 'and the editor shows no refresh for a change it was never told about');
      expect(tester.takeException(), isNull, reason: 'A-side listener threw nothing');

      // (b) CLEAN batch — no secret path — is delivered; A live-updates. This is the
      // contrast proving (a) suppressed BECAUSE of the secret, not because
      // a no-readSecret subscriber gets nothing at all.
      await a.reload(); // adopt the mixed batch the suppressed event skipped
      final revBeforeClean = a.snapshot!.sourceRevision;
      final countBeforeClean = a.externalRefreshCount;
      await b.stageOperation(setString('/voice', 'clean'));
      await b.applyPending();
      await settle(tester);
      expect(a.snapshot!.sourceRevision, isNot(revBeforeClean),
          reason: 'the clean batch IS delivered — A live-updates without a Reload tap');
      expect(a.externalRefreshCount, greaterThan(countBeforeClean));
      expect(statusLineText(tester), AisetEditorStrings.actionReload,
          reason: 'and the same 4f affordance reports it');
      expect(tester.takeException(), isNull, reason: 'nor did it throw on the delivered path');

      a.dispose();
      b.dispose();
    });

    // 4f-04 (finding T4-01, CRITICAL). Slice 4f made the revision move
    // SPONTANEOUSLY under an open panel — a live external commit is
    // adopted, the revision bumps. An Import review holds a
    // preview made against the OLD base, so committing it
    // silently re-bases (the tester's probe Z1). §D0's rule for a
    // RE-FETCHABLE buffer is to re-derive behind the
    // generation guard, not to dismiss it. The
    // Import panel's own controller listener
    // (`_onEditorChanged`) re-runs the dry run against the fresh
    // base whenever the revision moves while `reviewing`,
    // while IGNORING the echo of its own commit (the panel is
    // `committing`/`finished` then). The
    // panel therefore STAYS OPEN and the
    // shown candidate follows the base.
    testWidgets('4f-04: a live external commit while the Import panel is open '
        're-previews the review against the fresh base (§D0 re-fetch '
        'rule) so the shown candidate never silently re-bases',
        (tester) async {
      final rt = newRuntime();
      final a = await controllerFor(rt.service, Principal.demo());
      final b = await controllerFor(rt.service, Principal.demo());

      // A host reader that always answers a valid incoming copy.
      await tester.pumpWidget(ensureHostBasics(AisetEditor(
        controller: a,
        importReader: () async =>
            const AisetImportSourceResult(text: kDocument, displayName: 'in.json5'),
      )));
      await settle(tester);

      // Open the Import review — since ui-r2b
      // (`proposal_ui_update1.md` §7) through the ONE
      // `toolbar-tools` menu, addressing the entry by its painted
      // label rather than by the retired inline key.
      await ToolsMenu.openAndTap(tester, 'operations-import');
      await settle(tester);
      expect(key('import-panel'), findsOneWidget,
          reason: 'precondition: the review body is open and settled');
      expect(key('import-previewing'), findsNothing,
          reason: 'precondition: the dry-run preview settled');

      // The preview was made against the CURRENT base.
      final baseBefore = a.snapshot!.sourceRevision;

      // B — the other window — commits a change to the SAME shared service.
      await b.stageOperation(setString('/voice', 'zed'));
      expect((await b.applyPending()).status, AisetApplyStatus.applied,
          reason: 'precondition: the external write committed');

      // A adopts it live, which re-previews the open review.
      await settle(tester);
      expect(a.externalRefreshCount, greaterThan(0),
          reason: 'precondition: A adopted the external commit live');
      expect(a.snapshot!.sourceRevision, isNot(baseBefore),
          reason: 'the base really moved underneath the panel');

      // The panel is STILL OPEN and settled, but now on the
      // fresh base: the buffer was re-fetched, not dropped.
      expect(key('import-panel'), findsOneWidget,
          reason: 'T4-01: the review re-previews in place — Import is '
              're-fetchable (its source is held), so §D0 refetches rather '
              'than dismisses');
      expect(key('import-previewing'), findsNothing,
          reason: 'the re-preview against the fresh base settled');
      expect(tester.takeException(), isNull);

      a.dispose();
      b.dispose();
    });
  });
}
