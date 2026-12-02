/// `proposal_1.md` item 1: the Import panel's commit REPLAYS the
/// reviewed identity, and the core contract is
/// what protects a stale review.
///
/// `editor_ui4a_import_test`'s UI4a-04 Part B already pins the panel's
/// `REVISION_CONFLICT` rung with the base moved by an EXTERNAL service.
/// That case cannot exercise the binding, because a second
/// service leaves the panel's own cached state stale and
/// `_commit`'s pre-existing stale-read check refuses first. What
/// discriminates item 1 is a base move through the panel's OWN service
/// that the panel nevertheless does not self-heal.
///
/// This file adds exactly that case: a DIRTY DRAFT. The controller's
/// `_onExternalChange` returns without re-reading when the controller
/// `isDirty` (the amendment-8 draft-isolation rule), so the finding-T4-01
/// self-heal in the panel is BLIND by design — the controller's cached
/// snapshot is never refreshed, `_onEditorChanged` sees a matching
/// revision, and no re-preview fires. The same-service edit has however
/// moved the SERVICE's own state, so `_commit`'s stale-read check is
/// satisfied and only the reviewed-pair binding can refuse.
///
/// On the ORIGINAL core the commit would have read the
/// moved base itself, derived its expected
/// pair from that read, CAS-compared against ITSELF, and
/// stored: silently overwriting the other commit's write while reporting
/// `stored: true`. On the item-1 core the panel passes the
/// preview's `AisetImportReview`, the commit's expected
/// pair is the one the preview read, and the same write is
/// refused with `REVISION_CONFLICT` and stores nothing.
library;

import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:aiset_flutter/src/widgets/aiset_host_basics.dart'
    show ensureHostBasics;
import 'package:aiset_flutter/src/widgets/import_panel.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_utils/l10n_goldens.dart';
import 'test_utils/render_fixtures.dart';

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

  /// The commit-bound drain used by `editor_ui4a_import_test`.
  Future<void> settleCommit(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
    }
  }

  String textOf(WidgetTester tester, String keyName) =>
      tester.widget<Text>(key(keyName)).data!;

  /// The stored document: the six-leaf fixture plus a value for
  /// `extra`, so an incoming copy with a different `extra` is a real
  /// scalar collision.
  String docWith(String extraValue) => kSixLeafDocument.replaceFirst(
      'profiles: { p1: 2 },', 'extra: "$extraValue",\n  profiles: { p1: 2 },');

  /// Two services over ONE memory store. The controller runs on
  /// `service`; `other` shares the store and is the concurrent committer.
  Future<_Harness> harness(String document) async {
    final store = AisetMemoryStorage(initialText: document);
    AisetDocumentRegistration registration() => AisetDocumentRegistration(
          documentId: 'cfg',
          storage: store,
          descriptorSource: kRenderDescriptor,
        );
    final service = AisetService()..register(registration());
    final other = AisetService()..register(registration());
    final controller = AisetEditorController(
      service: service,
      documentId: 'cfg',
      principal: Principal.demo(),
      snapshot: await service.load('cfg', principal: Principal.demo()),
    );
    return _Harness(store, service, other, controller);
  }

  Future<void> pumpPanel(WidgetTester tester, Widget panel) async {
    tester.view.physicalSize = const Size(1200, 8000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(panel);
    await tester.pump();
  }

  Future<void> openImport(
    WidgetTester tester,
    _Harness h, {
    required String text,
  }) async {
    await pumpPanel(
      tester,
      ensureHostBasics(ImportPanel(
        controller: h.controller,
        reader: () async => AisetImportSourceResult(text: text, displayName: 'incoming.json5'),
        onClose: () {},
      )),
    );
    await settle(tester);
    expect(key('import-panel'), findsOneWidget,
        reason: 'precondition: the review body is rendered');
    expect(key('import-previewing'), findsNothing,
        reason: 'precondition: the dry-run preview has settled');
  }

  group('item 1: the panel replays the reviewed identity, so a base move the '
      'controller refuses to self-heal is still refused by the core', () {
    testWidgets('a SAME-SERVICE edit between preview and commit, with a dirty draft that '
        'blinds the T4-01 self-heal, is refused REVISION_CONFLICT and '
        'does not overwrite the edit', (tester) async {
      final h = await harness(docWith('old'));
      final reviewedBase = h.controller.snapshot!.sourceRevision;

      // 1. Open the Import panel and settle a valid preview at R1.
      await openImport(tester, h, text: docWith('new'));

      // 2. Make the controller DIRTY. The controller's
      // `_onExternalChange` returns without re-reading while the draft is
      // staged (the amendment-8 draft-isolation rule), so the panel's
      // finding-T4-01 self-heal is BLIND here by design: nothing will
      // drop the settled preview and nothing will re-preview.
      await h.controller.stageOperations(const [
        AisetOperation(
          kind: AisetOperationKind.set,
          path: '/ui/volume',
          valueText: '7',
        ),
      ]);
      expect(h.controller.isDirty, isTrue,
          reason: 'precondition: a staged draft is what stops the controller refreshing');
      await settle(tester);
      expect(key('import-previewing'), findsNothing,
          reason: 'fixture: no re-preview is in flight');
      expect(key('import-commit-button'), findsOneWidget,
          reason: 'the stale review is still on screen and the commit is still armed');

      // 3. An ordinary edit through the panel's OWN service lands
      // between the preview and the confirmation — the exact shape
      // `proposal_1.md` item 1 describes. It moves the
      // service's cached state to R2, so at commit time
      // the store and the service agree on R2:
      // `_commit`'s own stale-read check is satisfied and
      // ONLY the reviewed-pair binding can refuse.
      final edit = await h.service.applyOperations(
        'cfg',
        const [
          AisetOperation(
            kind: AisetOperationKind.set,
            path: '/extra',
            valueText: '"concurrent"',
          ),
        ],
        expected: RevisionPair(
          source: reviewedBase,
          descriptor: h.controller.snapshot!.descriptorRevision,
        ),
        principal: Principal.demo(),
      );
      expect(edit.stored, isTrue, reason: '${edit.failure}');
      expect(h.store.text, contains('"concurrent"'),
          reason: 'fixture: the edit is the store\'s current head');
      expect(h.controller.snapshot!.sourceRevision, reviewedBase,
          reason: 'fixture: the controller is still on the reviewed revision, so '
              '`_onEditorChanged` sees no move and never re-previews');

      // 4. Confirm the R1 review.
      await tester.ensureVisible(key('import-commit-button'));
      await tester.tap(key('import-commit-button'), warnIfMissed: false);
      await settleCommit(tester);

      // 5. The §D1 stale rung, driven by the CORE's reviewed-pair refusal
      // rather than by anything the panel knows.
      expect(tester.takeException(), isNull,
          reason: 'a REVISION_CONFLICT value never throws into the tree (§D0)');
      expect(
          textOf(tester, 'import-refused'),
          contains('${AisetEditorStrings.importRefused}: '
              '${AisetErrorCode.revisionConflict}'),
          reason: 'the refusal names the core\'s stable code (amendment 26)');
      expect(key('import-stale-review'), findsOneWidget);
      expect(key('import-reload-review'), findsOneWidget);
      expect(key('import-done'), findsNothing, reason: 'the stale review stored nothing');

      // THE DECISIVE ASSERTION: the edit made during the
      // review window stands byte-for-byte. Pre-fix this is where
      // the panel's commit silently overwrote it and answered done.
      expect(h.store.text, contains('"concurrent"'),
          reason: 'item 1: the write that landed during the review window is NOT '
              'overwritten');
      expect(h.store.text, isNot(contains('"new"')),
          reason: 'the panel\'s reviewed candidate never reached the store');

      // The draft survives the refusal: the panel never touches the
      // controller's draft, and a refusal does not clear it.
      expect(h.controller.isDirty, isTrue,
          reason: 'the refusal changes nothing about the user\'s staged draft');
      expect(h.controller.stagedOperations, hasLength(1));

      // No automatic re-commit anywhere behind the refusal.
      await settleCommit(tester);
      expect(key('import-done'), findsNothing);
      expect(h.store.text, contains('"concurrent"'),
          reason: 'no hidden retry wrote over the edit');
    });

    testWidgets('a commit with a settled preview and no move still '
        'stores, so the binding does not wedge the happy path', (tester) async {
      final h = await harness(docWith('old'));
      await openImport(tester, h, text: docWith('new'));

      await tester.ensureVisible(key('import-flag-chip-preference-update'));
      await tester.tap(key('import-flag-chip-preference-update'), warnIfMissed: false);
      await settle(tester);

      await tester.ensureVisible(key('import-commit-button'));
      await tester.tap(key('import-commit-button'), warnIfMissed: false);
      await settleCommit(tester);

      expect(tester.takeException(), isNull);
      expect(textOf(tester, 'import-done'), AisetEditorStrings.importDone,
          reason: 'a stored commit says so (§D1 state 4)');
      expect(h.store.text, contains('"new"'),
          reason: 'the reviewed candidate reached the store');
    });
  });
}

/// The two-services-over-one-store fixture pair (see `harness`).
class _Harness {
  const _Harness(this.store, this.service, this.other, this.controller);

  /// The single shared memory store.
  final AisetMemoryStorage store;

  /// The service the controller (and the panel) runs on.
  final AisetService service;

  /// The second service over the same store: the concurrent committer.
  final AisetService other;

  /// The editor controller under test.
  final AisetEditorController controller;
}
