import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_utils/fixtures.dart';

// The draft state machine: stage → validate → apply over a
// memory-seeded document, plus the dirty flag, revert/reload
// semantics, the change notification and the unmodifiable
// views the widget layer reads.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('stage → validate → apply round trip', () {
    test('a staged set validates as a dry run and commits through '
        'the pipeline', () async {
      final store = AisetMemoryStorage(initialText: kDocument);
      final controller = await openController(store: store);
      final before = controller.snapshot!;

      await controller.stageOperation(
          const AisetOperation(kind: AisetOperationKind.set, path: '/volume',
              valueText: '7'));

      final check = await controller.validatePending();
      expect(check.valid, isTrue, reason: '${check.issues}');
      expect(check.candidateText, contains('volume: 7'));
      expect(store.text, kDocument, reason: 'a dry run wrote nothing');

      final applied = await controller.applyPending();
      expect(applied.status, AisetApplyStatus.applied);
      expect(applied.write!.stored, isTrue);
      expect(applied.write!.applicationState, ApplicationState.applied);
      expect(store.text, contains('volume: 7'));
      expect(store.text, contains('// the loudness knob'),
          reason: 'the pipeline preserved the untouched comment');
      final after = controller.snapshot!;
      expect(after.sourceRevision, isNot(before.sourceRevision));
      expect(after.storedAt('/volume'), 7);
      expect(controller.stagedOperations, isEmpty);
      expect(controller.isDirty, isFalse);
    });

    test('editing during validation does not publish an older candidate', () async {
      final controller = await openController();
      addTearDown(controller.dispose);
      await controller.stageOperation(
          const AisetOperation(kind: AisetOperationKind.set, path: '/volume', valueText: '4'));
      final checking = controller.validatePending();
      await controller.stageOperation(
          const AisetOperation(kind: AisetOperationKind.set, path: '/volume', valueText: '99'));

      final earlier = await checking;
      expect(earlier.valid, isTrue);
      expect(controller.validationIsCurrent(earlier), isFalse);
      expect(controller.lastValidation, isNull);
      final current = await controller.validatePending();
      expect(current.valid, isFalse);
      expect(controller.lastValidation, same(current));
    });

    test('an out-of-range staged value is reported by the service, not '
        'by a controller re-implementation, and writes nothing', () async {
      final store = AisetMemoryStorage(initialText: kDocument);
      final controller = await openController(store: store);
      await controller.stageOperation(
          const AisetOperation(kind: AisetOperationKind.set, path: '/volume',
              valueText: '99'));

      final check = await controller.validatePending();
      expect(check.valid, isFalse);
      expect(check.issues.map((issue) => issue.rule), contains('maximum'));
      expect(check.failure, isNull,
          reason: 'a dry run REPORTS an invalid batch through its issues');

      final applied = await controller.applyPending();
      expect(applied.status, AisetApplyStatus.refused);
      expect(applied.write!.failure!.code, AisetErrorCode.validationError);
      expect(store.text, kDocument);
      expect(controller.isDirty, isTrue, reason: 'a refused batch keeps the draft');
    });
  });

  group('dirty tracking and change notification', () {
    test('dirty follows the draft through stage, clear and apply', () async {
      final controller = await openController();
      var notifications = 0;
      controller.addListener(() => notifications++);

      expect(controller.isDirty, isFalse);
      await controller
          .stageOperations(const [
        AisetOperation(kind: AisetOperationKind.set, path: '/volume', valueText: '4'),
        AisetOperation(kind: AisetOperationKind.set, path: '/voice', valueText: '"zoe"'),
      ]);
      expect(controller.isDirty, isTrue);
      expect(controller.stagedOperations.length, 2);
      expect(controller.pendingOperations.map((op) => op.path), ['/volume', '/voice']);
      expect(notifications, greaterThan(0));

      controller.removeStaged(0);
      expect(controller.stagedOperations.single.path, '/voice');
      expect(controller.isDirty, isTrue);

      controller.clearStaged();
      expect(controller.isDirty, isFalse);
      expect(controller.stagedOperations, isEmpty);

      await controller.stageOperation(
          const AisetOperation(kind: AisetOperationKind.set, path: '/volume', valueText: '6'));
      expect(controller.isDirty, isTrue);
      await controller.applyPending();
      expect(controller.isDirty, isFalse);
    });

    test('an empty draft validates as a no-op, and an empty apply is the '
        'service\'s own BAD_REQUEST refusal with nothing written', () async {
      final store = AisetMemoryStorage(initialText: kDocument);
      final controller = await openController(store: store);
      final empty = await controller.validatePending();
      expect(empty.valid, isTrue);
      expect(empty.issues, isEmpty);
      expect(empty.candidateText, kDocument);

      final refused = await controller.applyPending();
      expect(refused.status, AisetApplyStatus.refused);
      // HUI-09: even the empty-batch rule is the SERVICE's
      // (amendment 8's `At least one operation is required`),
      // not a controller re-implementation.
      expect(refused.write!.failure!.code, AisetErrorCode.badRequest);
      expect(store.text, kDocument);
    });
  });

  group('revert, reload and the immutability of what is handed out', () {
    test('revert drops the draft and leaves the source alone', () async {
      final store = AisetMemoryStorage(initialText: kDocument);
      final controller = await openController(store: store);
      await controller.stageOperation(
          const AisetOperation(kind: AisetOperationKind.set, path: '/volume', valueText: '9'));
      controller.revert();
      expect(controller.isDirty, isFalse);
      expect(controller.lastValidation, isNull, reason: 'a stale stamp must not outlive its draft');
      expect(store.text, kDocument);
      expect(controller.snapshot!.storedAt('/volume'), 3);
    });

    test('reload adopts an external edit and KEEPS the draft', () async {
      final store = AisetMemoryStorage(initialText: kDocument);
      final controller = await openController(store: store);
      final before = controller.snapshot!.sourceRevision;
      await controller.stageOperation(
          const AisetOperation(kind: AisetOperationKind.set, path: '/voice', valueText: '"bob"'));

      store.writeExternally(kDocument.replaceFirst('voice: "amy"', 'voice: "finn"'));
      final reloaded = await controller.reload();
      expect(reloaded.failure, isNull);
      expect(reloaded.snapshot!.sourceRevision, isNot(before));
      expect(controller.snapshot!.storedAt('/voice'), 'finn');
      expect(controller.stagedOperations.length, 1,
          reason: 'amendment 8: the UI keeps the draft across a reread');
    });

    test('the views the widget layer reads are unmodifiable', () async {
      final controller = await openController();
      await controller.stageOperation(
          const AisetOperation(kind: AisetOperationKind.set, path: '/volume', valueText: '2'));
      expect(() => controller.stagedOperations.clear(), throwsUnsupportedError);
      expect(() => controller.pendingOperations.add(
          const AisetOperation(kind: AisetOperationKind.remove, path: '/voice')),
          throwsUnsupportedError);
      final check = await controller.validatePending();
      expect(() => check.issues.add(const AisetIssue(rule: 'x', path: '', message: 'y')),
          throwsUnsupportedError);
      final hits = controller.search('volume');
      expect(() => hits.hits.clear(), throwsUnsupportedError);
      expect(() => hits.hits.single.matchedOn.clear(), throwsUnsupportedError);
    });
  });
}
