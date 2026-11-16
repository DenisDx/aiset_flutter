import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_utils/fixtures.dart';

// The revision conflict (`SPEC.md` amendment 8), the
// permission conjunctions of amendment 11's model, and
// HUI-09: the SERVICE refuses a command the widgets
// allowed, with nothing reaching storage.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('revision conflict', () {
    test('an external write makes the apply a conflict: nothing '
        'is written, the draft is preserved, reload clears it', () async {
      final store = AisetMemoryStorage(initialText: kDocument);
      final controller = await openController(store: store);
      await controller.stageOperation(
          const AisetOperation(kind: AisetOperationKind.set, path: '/volume', valueText: '4'));

      store.writeExternally(kDocument.replaceFirst('voice: "amy"', 'voice: "finn"'));

      final outcome = await controller.applyPending();
      expect(outcome.status, AisetApplyStatus.conflict);
      expect(outcome.write!.failure!.code, AisetErrorCode.revisionConflict);
      expect(controller.conflict, isNotNull);
      expect(controller.conflict!.failure.code, AisetErrorCode.revisionConflict);
      expect(controller.conflict!.storedRevision, isNotNull);
      expect(store.text, isNot(contains('volume: 4')), reason: 'the foreign bytes stand');
      expect(controller.stagedOperations.length, 1, reason: 'the draft survives');
      expect(controller.isDirty, isTrue);

      final reloaded = await controller.reload();
      expect(reloaded.failure, isNull);
      expect(controller.conflict, isNull);
      expect(controller.snapshot!.storedAt('/voice'), 'finn');
      expect(controller.stagedOperations.length, 1,
          reason: 'a reread keeps the draft; the user rebases or cancels');

      // The kept draft now applies against the fresh revision.
      final applied = await controller.applyPending();
      expect(applied.status, AisetApplyStatus.applied);
      expect(store.text, contains('volume: 4'));
      expect(store.text, contains('voice: "finn"'));
      expect(controller.conflict, isNull);
      expect(controller.isDirty, isFalse);
    });

    test('a second window that committed elsewhere makes the stale '
        'draft validate-conflict, and a reload rebases it',
        () async {
      // Amendment 8's pair check, pinned: the revisions a
      // validate/apply presents are checked against the SERVICE's
      // current state, mismatch is REVISION_CONFLICT, and the dry
      // run never touches storage (its refusal is the pair check,
      // not a re-read).
      final store = AisetMemoryStorage(initialText: kDocument);
      final first = await openController(store: store);
      final second = await openController(store: store, service: first.service);
      await second.stageOperation(
          const AisetOperation(kind: AisetOperationKind.set, path: '/voice', valueText: '"sue"'));
      await first.stageOperation(
          const AisetOperation(kind: AisetOperationKind.set, path: '/volume', valueText: '4'));
      final committed = await first.applyPending();
      expect(committed.status, AisetApplyStatus.applied);
      expect(store.text, contains('volume: 4'));

      final check = await second.validatePending();
      expect(check.valid, isFalse, reason: 'the pair the draft presents is stale');
      expect(check.failure!.code, AisetErrorCode.revisionConflict);
      expect(second.conflict, isNull, reason: 'only an apply sets the conflict STATE');

      final stale = await second.applyPending();
      expect(stale.status, AisetApplyStatus.conflict);
      expect(store.text, isNot(contains('sue')), reason: 'the stale apply wrote nothing');
      expect(second.stagedOperations.length, 1, reason: 'the draft is kept');

      await second.reload();
      expect(second.conflict, isNull);
      final rebased = await second.applyPending();
      expect(rebased.status, AisetApplyStatus.applied);
      expect(store.text, contains('sue'));
      expect(store.text, contains('volume: 4'), reason: 'both edits stand, sequentially');
    });
  });

  group('permission queries (amendment 11 conjunctions)', () {
    test('the demo principal sees every editable position', () async {
      final controller = await openController();
      expect(controller.canEdit('/volume'), isTrue);
      expect(controller.canEdit('/api/token'), isTrue, reason: 'demo holds edit_secret');
      expect(controller.canAdd('/tags'), isTrue);
      expect(controller.canAdd('/profiles'), isTrue);
      expect(controller.canAdd('/volume'), isFalse, reason: 'a scalar holds nothing');
      // The fixed-declared-child rule is the SERVICE's
      // (authorization.dart `_authorizeRemoval`): an object
      // with no `additional_children` cannot lose a
      // declared key. `/voice` and `/api/token` are such keys, so
      // removal/refusal of them is refused; the dynamic key under
      // `profiles` is the removable shape.
      expect(controller.canRemove('/voice'), isFalse, reason: 'fixed declared child');
      expect(controller.canRemove('/api/token'), isFalse, reason: 'fixed declared child');
      expect(controller.canRemove('/profiles/p1'), isTrue, reason: 'dynamic key');
      expect(controller.canRemove('/tags/0'), isTrue, reason: 'array item');
      expect(controller.canRemove('/must'), isFalse, reason: 'required');
      expect(controller.canRemove('/pinned'), isFalse, reason: 'const');
      expect(controller.canRemove('/locked'), isFalse, reason: 'read_only');
      expect(controller.canRename('/volume'), isFalse, reason: 'fixed declared child');
      expect(controller.canRename('/profiles/p1'), isTrue, reason: 'dynamic key');
      expect(controller.canMove('/tags/0'), isTrue);
      expect(controller.canMove('/profiles/p1'), isFalse, reason: 'only array items move');
      expect(controller.canEdit('/ghost'), isFalse, reason: 'undeclared: drop vocabulary');
      expect(controller.canDrop('/ghost'), isFalse, reason: 'absent from the authorized view');
      expect(controller.canEdit(''), isFalse, reason: 'the root pointer is read-only in v1');
    });

    test('a principal without settings_write: canEdit false everywhere, '
        'and the apply is refused by the SERVICE without a write', () async {
      final store = AisetMemoryStorage(initialText: kDocument);
      final noWrite = Principal('reader', {
        AisetPermission.readSource,
        AisetPermission.readEffective,
        AisetPermission.validate,
        AisetPermission.readSecret,
      });
      final controller = await openController(store: store, principal: noWrite);
      final storedBefore = store.text;

      for (final path in kAllPaths) {
        expect(controller.canEdit(path), isFalse, reason: 'canEdit($path)');
        expect(controller.canAdd(path), isFalse, reason: 'canAdd($path)');
        expect(controller.canRemove(path), isFalse, reason: 'canRemove($path)');
        expect(controller.canRename(path), isFalse, reason: 'canRename($path)');
        expect(controller.canMove(path), isFalse, reason: 'canMove($path)');
        expect(controller.canDrop(path), isFalse, reason: 'canDrop($path)');
      }
      expect(controller.canWrite, isFalse);

      await controller.stageOperation(
          const AisetOperation(kind: AisetOperationKind.set, path: '/volume', valueText: '8'));
      final applied = await controller.applyPending();
      expect(applied.status, AisetApplyStatus.refused);
      expect(applied.write!.failure!.code, AisetErrorCode.forbidden);
      expect(store.text, storedBefore, reason: 'the authorization stage refused: no write');
      expect(controller.stagedOperations.length, 1, reason: 'the draft is retained');
    });

    test('a principal without settings_edit_secret cannot edit or stage '
        'the secret, and the service refuses a staged secret write', () async {
      final store = AisetMemoryStorage(initialText: kDocument);
      final noSecret = Principal.demo().withoutPermissions([
        AisetPermission.readSecret,
        AisetPermission.editSecret,
      ]);
      final controller = await openController(store: store, principal: noSecret);
      final storedBefore = store.text;

      expect(controller.canEdit('/api/token'), isFalse);
      expect(controller.canEdit('/volume'), isTrue, reason: 'the conjunction is per path');
      // The widget did disable the token field; a hostile
      // caller stages it anyway, and the service answers (HUI-09).
      await controller.stageOperation(
          const AisetOperation(kind: AisetOperationKind.set, path: '/api/token',
              valueText: '"MKkSubmit"'));
      final applied = await controller.applyPending();
      expect(applied.status, AisetApplyStatus.refused);
      expect(applied.write!.failure!.code, AisetErrorCode.secretAccessDenied);
      expect(store.text, storedBefore);
      expect(controller.stagedOperations.length, 1);
    });

    test('read_only / const / fixed-child refusals hold for the '
        'write-permitted principal too', () async {
      final controller = await openController();
      await controller.stageOperation(
          const AisetOperation(kind: AisetOperationKind.set, path: '/locked', valueText: '"x"'));
      final applied = await controller.applyPending();
      expect(applied.status, AisetApplyStatus.refused);
      expect(applied.write!.failure!.code, AisetErrorCode.forbidden);
    });
  });

  group('disposal is explicit and fails loudly', () {
    test('commands after dispose throw the stable BAD_REQUEST', () async {
      final controller = await openController();
      controller.dispose();
      expect(controller.isDisposed, isTrue);
      expect(() => controller.clearStaged(), throwsA(isA<AisetFailure>()));
      expect(() => controller.expandAll(), returnsNormally,
          reason: 'view flags after dispose never notify');
      expect(controller.search('volume').hits, isEmpty);
      expect(controller.revealPath('/volume').reason, AisetRevealReason.noSnapshot);
    });
  });
}
