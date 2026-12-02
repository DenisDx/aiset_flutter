import 'dart:async';

import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_utils/fixtures.dart';

// `proposal_1.md` item #2: an Apply that is IN FLIGHT must not clear
// the edits it did not submit. `applyPending` copies the draft, hands
// that copy to the service, and on success retires EXACTLY the batch
// it submitted — matched by occurrence identity, never a blind
// clear and never a prefix count of a list the user may have
// appended to meanwhile.
//
// THE SAME BOUNDARY for the other two draft commands while an Apply is
// in flight — the rule `clearStaged`/`removeStaged` document:
// a submitted operation is neither revertible nor removable until its
// write settles, so Revert drops only the never-submitted remainder
// and `removeStaged` refuses a submitted position with the stable
// `BAD_REQUEST`. Nothing that has an UNKNOWN outcome can be lost,
// and nothing the user staged after the submit is silently wiped.
//
// NO TIMER AND NO REAL DEVICE (the proposal's Accept bullet). The
// in-flight window is opened with a pre-commit probe suspended on a
// `Completer` — the very shape item #2 describes ("Holding a
// pre-commit probe open, staging a second edit and releasing the
// probe") — and every wait here is on a Future a test controls.
// Nothing schedules a `Timer`: the service runs with the documented
// test-only `callbackTimeout: null` so a held probe is never timed
// out into ending the window early, and the controller's 4f live
// refresh is a microtask, not a timer.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  AisetOperation setVolume(String value) =>
      AisetOperation(kind: AisetOperationKind.set, path: '/volume', valueText: value);

  AisetOperation setVoice(String value) => AisetOperation(
      kind: AisetOperationKind.set, path: '/voice', valueText: '"$value"');

  AisetOperation appendTag(String value) => AisetOperation(
      kind: AisetOperationKind.add, path: '/tags/-', valueText: '"$value"');

  AisetOperation removeKey(String path) =>
      AisetOperation(kind: AisetOperationKind.remove, path: path);

  /// The memory-store double, the service over it, and the optional
  /// suspended probe.
  Future<_Runtime> newRuntime({_SuspendedProbe? probe}) async {
    final runtime = _Runtime();
    final service = AisetService(callbackTimeout: null)
      ..register(AisetDocumentRegistration(
        documentId: 'cfg',
        storage: runtime.store,
        descriptorSource: kDescriptor,
      ));
    if (probe != null) service.onProbeChanges(probe.call);
    runtime.service = service;
    return runtime;
  }

  /// A controller over [runtime] — the bare-wired shape of
  /// `editor_ui4f_subscriptions_test.dart`.
  Future<AisetEditorController> controllerOf(_Runtime runtime) async =>
      AisetEditorController(
        service: runtime.service,
        documentId: 'cfg',
        principal: Principal.demo(),
        snapshot: await runtime.service.load('cfg', principal: Principal.demo()),
      );

  group('the in-flight Apply retires only its own batch', () {
    // The Accept bullet, first clause: "a suspended Apply followed by
    // staging B stores only A; B remains visible and dirty".
    test('an edit staged while the Apply is suspended is neither committed '
        'nor cleared: it stays pending and the editor stays dirty', () async {
      final probe = _SuspendedProbe();
      final runtime = await newRuntime(probe: probe);
      final controller = await controllerOf(runtime);
      addTearDown(controller.dispose);
      final revisionBefore = controller.snapshot!.sourceRevision;

      final a = setVolume('7');
      await controller.stageOperation(a);
      final firstPending = controller.applyPending();
      await probe.entered.future; // A is submitted and the write is in flight

      final b = setVoice('bob');
      await controller.stageOperation(b);
      expect(controller.stagedOperations, hasLength(2));

      probe.release();
      final applied = await firstPending;
      expect(applied.status, AisetApplyStatus.applied);
      expect(applied.write!.stored, isTrue);

      // Only A reached storage; B is still the user's work.
      expect(runtime.store.committed, hasLength(1));
      expect(runtime.store.committed.single, contains('volume: 7'));
      expect(runtime.store.committed.single, isNot(contains('bob')),
          reason: 'exactly the batch the call submitted was written');
      expect(controller.isDirty, isTrue,
          reason: 'item #2: B stays dirty instead of being wiped by the finished Apply');
      expect(controller.stagedOperations, hasLength(1));
      expect(controller.stagedOperations.single, same(b),
          reason: 'the survivor is the later edit itself, not a copy of the old draft');
      expect(controller.stagedOperations.any((operation) => operation.path == '/volume'), isFalse,
          reason: 'the committed operation retired');
      expect(controller.conflict, isNull);
      expect(controller.lastValidation, isNull);
      expect(controller.snapshot!.sourceRevision, isNot(revisionBefore),
          reason: 'the base advanced to the committed revision');

      // The amendment-8 shape of the survivor: it was NOT silently
      // rebased onto the committed result, it stays pending and the
      // NEXT Apply re-checks it against the fresh base, where it
      // commits normally.
      final second = await controller.applyPending();
      expect(second.status, AisetApplyStatus.applied);
      expect(runtime.store.committed, hasLength(2));
      expect(runtime.store.text, contains('bob'));
      expect(controller.isDirty, isFalse);
    });

    test('the submitted batch retires EXACTLY ONCE: a later Apply commits '
        'the surviving edit without re-committing the stored one', () async {
      final probe = _SuspendedProbe();
      final runtime = await newRuntime(probe: probe);
      final controller = await controllerOf(runtime);
      addTearDown(controller.dispose);

      // An APPEND makes a double commit observable: committing the
      // same batch twice would put "gamma" in the array twice.
      final a = appendTag('gamma');
      await controller.stageOperation(a);
      final firstPending = controller.applyPending();
      await probe.entered.future;

      final b = setVoice('bob');
      await controller.stageOperation(b);
      probe.release();
      expect((await firstPending).status, AisetApplyStatus.applied);

      expect(controller.stagedOperations, [b], reason: 'A retired, B survived');
      expect(_countMatches(runtime.store.text!, 'gamma'), 1);
      expect(_countMatches(runtime.store.text!, 'bob'), 0,
          reason: 'B was not committed by A\'s write');

      final second = await controller.applyPending();
      expect(second.status, AisetApplyStatus.applied);
      expect(runtime.store.committed, hasLength(2));
      expect(_countMatches(runtime.store.text!, 'gamma'), 1,
          reason: 'the retired batch is not re-submitted by a later Apply');
      expect(_countMatches(runtime.store.text!, 'bob'), 1);
      expect(controller.stagedOperations, isEmpty);
    });

    test('a normal Apply with nothing staged during the flight still retires '
        'the whole draft (the common path is unchanged)', () async {
      final runtime = await newRuntime();
      final controller = await controllerOf(runtime);
      addTearDown(controller.dispose);
      await controller.stageOperations([setVolume('7'), removeKey('/profiles/p1')]);

      final applied = await controller.applyPending();
      expect(applied.status, AisetApplyStatus.applied);
      expect(controller.stagedOperations, isEmpty);
      expect(controller.isDirty, isFalse);
      expect(runtime.store.text, contains('volume: 7'));
    });
  });

  group('refusal and uncertainty preserve the uncommitted draft', () {
    // Accept bullet: "Refusal preserves the uncommitted draft".
    test('a probe veto during the flight writes nothing and keeps A and B as '
        'the same pending occurrences', () async {
      final probe = _SuspendedProbe(vetoOnRelease: true);
      final runtime = await newRuntime(probe: probe);
      final controller = await controllerOf(runtime);
      addTearDown(controller.dispose);
      final storedBefore = runtime.store.text;
      final revisionBefore = controller.snapshot!.sourceRevision;

      final a = setVolume('7');
      await controller.stageOperation(a);
      final pending = controller.applyPending();
      await probe.entered.future;

      final b = setVoice('bob');
      await controller.stageOperation(b);

      probe.release();
      final refused = await pending;
      expect(refused.status, AisetApplyStatus.refused);
      expect(refused.write!.failure!.code, AisetErrorCode.validationError,
          reason: 'a host veto is reported as the VALIDATION_ERROR the core defines');
      expect(runtime.store.text, storedBefore, reason: 'nothing was written');
      expect(runtime.store.committed, isEmpty);
      expect(controller.snapshot!.sourceRevision, revisionBefore,
          reason: 'the base did not move, so nothing retired');
      expect(controller.isDirty, isTrue);
      expect(controller.stagedOperations, hasLength(2));
      expect(controller.stagedOperations[0], same(a));
      expect(controller.stagedOperations[1], same(b),
          reason: 'the WHOLE uncommitted draft survives a refusal, occurrence for occurrence');
    });

    test('an uncertain commit retires nothing and repeats no write', () async {
      final runtime = await newRuntime();
      final controller = await controllerOf(runtime);
      addTearDown(controller.dispose);
      runtime.store.uncertainNextCas = true;

      final a = setVolume('7');
      await controller.stageOperation(a);
      final uncertain = await controller.applyPending();

      expect(uncertain.status, AisetApplyStatus.uncertain);
      expect(uncertain.write!.commit!.uncertain, isTrue);
      expect(runtime.store.committed, isEmpty);
      expect(runtime.store.casCalls, 1, reason: 'amendment 8: re-read, the write never repeated');
      expect(controller.isDirty, isTrue);
      expect(controller.stagedOperations, [a],
          reason: 'an unsettled outcome keeps the submitted batch pending');
    });
  });

  group('stored:true with apply_failed retires the batch exactly once', () {
    test('the stored batch retires once, the later edit survives, and the '
        'survivor commits without re-storing the first', () async {
      final probe = _SuspendedProbe();
      var handlerCalls = 0;
      final runtime = await newRuntime(probe: probe);
      runtime.service.onApplication((previous, current, changedPaths) {
        handlerCalls++;
        if (handlerCalls == 1) throw StateError('the host cannot apply this');
      });
      final controller = await controllerOf(runtime);
      addTearDown(controller.dispose);

      // `/volume` is the declared `apply: live` path, so the failing
      // host handler is reached (the amendment-8/APP-01 shape).
      final a = setVolume('7');
      await controller.stageOperation(a);
      final firstPending = controller.applyPending();
      await probe.entered.future;
      final b = setVolume('9');
      await controller.stageOperation(b);
      probe.release();

      final first = await firstPending;
      expect(first.write!.stored, isTrue, reason: 'a committed file is never unsaved');
      expect(first.status, AisetApplyStatus.applyFailed);
      expect(first.write!.applicationState, ApplicationState.applyFailed);
      expect(runtime.store.committed, hasLength(1), reason: 'A is on disk exactly once');
      expect(controller.stagedOperations, [b],
          reason: 'apply_failed retires the submitted batch ONCE and keeps B');
      expect(controller.isDirty, isTrue);

      final second = await controller.applyPending();
      expect(second.status, AisetApplyStatus.applied);
      expect(runtime.store.committed, hasLength(2));
      expect(runtime.store.committed.first, contains('volume: 7'));
      expect(runtime.store.committed.first, isNot(contains('volume: 9')));
      expect(runtime.store.committed.last, contains('volume: 9'));
      expect(handlerCalls, 2, reason: 'the host applied the committed change twice: A then B');
      expect(controller.isDirty, isFalse);
    });
  });

  group('the same boundary for Revert and remove during an Apply', () {
    test('Revert during a suspended Apply drops ONLY the never-submitted '
        'remainder and keeps the submitted batch for its own Apply',
        () async {
      final probe = _SuspendedProbe();
      final runtime = await newRuntime(probe: probe);
      final controller = await controllerOf(runtime);
      addTearDown(controller.dispose);

      final a1 = setVolume('7');
      final a2 = removeKey('/profiles/p1');
      await controller.stageOperations([a1, a2]);
      final pending = controller.applyPending();
      await probe.entered.future;

      final b = setVoice('bob');
      await controller.stageOperation(b);

      controller.revert();
      expect(controller.stagedOperations, hasLength(2),
          reason: 'the submitted batch is NOT revertible while its outcome is unknown');
      expect(controller.stagedOperations[0], same(a1));
      expect(controller.stagedOperations[1], same(a2));
      expect(controller.isDirty, isTrue);
      expect(runtime.store.committed, isEmpty, reason: 'Revert alone writes nothing');

      probe.release();
      final applied = await pending;
      expect(applied.status, AisetApplyStatus.applied);
      expect(runtime.store.committed, hasLength(1));
      expect(runtime.store.committed.single, contains('volume: 7'));
      expect(runtime.store.committed.single, isNot(contains('bob')),
          reason: 'the reverted remainder was never handed to the service');
      expect(controller.stagedOperations, isEmpty,
          reason: 'the batch Revert had to keep retires when its own Apply settles');
      expect(controller.isDirty, isFalse);
    });

    test('removeStaged refuses a position an in-flight Apply submitted and '
        'still drops a later edit by position', () async {
      final probe = _SuspendedProbe();
      final runtime = await newRuntime(probe: probe);
      final controller = await controllerOf(runtime);
      addTearDown(controller.dispose);

      final a1 = setVolume('7');
      final a2 = removeKey('/profiles/p1');
      await controller.stageOperations([a1, a2]);
      final pending = controller.applyPending();
      await probe.entered.future;

      final b = setVoice('bob');
      await controller.stageOperation(b);
      expect(controller.stagedOperations, hasLength(3));

      for (final submitted in [0, 1]) {
        expect(() => controller.removeStaged(submitted),
            throwsA(isA<AisetFailure>().having(
                (failure) => failure.code, 'code', AisetErrorCode.badRequest)),
            reason: 'position $submitted belongs to the batch in flight');
      }
      expect(() => controller.removeStaged(9),
          throwsA(isA<AisetFailure>().having(
              (failure) => failure.code, 'code', AisetErrorCode.badRequest)),
          reason: 'the out-of-range rule stands');
      expect(controller.stagedOperations, hasLength(3), reason: 'a refused command changed nothing');

      controller.removeStaged(2); // the later edit is not protected
      expect(controller.stagedOperations, hasLength(2));
      expect(controller.stagedOperations[0], same(a1));
      expect(controller.stagedOperations[1], same(a2));

      probe.release();
      final applied = await pending;
      expect(applied.status, AisetApplyStatus.applied);
      expect(controller.isDirty, isFalse);
      expect(runtime.store.committed.single, contains('volume: 7'));
      expect(runtime.store.committed.single, isNot(contains('bob')));
    });

    test('with nothing in flight, Revert still drops the whole draft and '
        'an empty draft notifies nobody', () async {
      final runtime = await newRuntime();
      final controller = await controllerOf(runtime);
      addTearDown(controller.dispose);
      await controller.stageOperations([setVolume('7'), setVoice('zoe')]);
      var notifications = 0;
      controller.addListener(() => notifications++);

      controller.revert();
      expect(controller.stagedOperations, isEmpty);
      expect(controller.isDirty, isFalse);
      expect(notifications, 1);
      expect(runtime.store.text, kDocument);

      controller.revert();
      expect(notifications, 1);
    });
  });
}

/// How many non-overlapping [needle] occurrences [haystack] holds.
int _countMatches(String haystack, String needle) {
  var count = 0;
  for (var index = haystack.indexOf(needle);
      index >= 0;
      index = haystack.indexOf(needle, index + needle.length)) {
    count++;
  }
  return count;
}

/// A pre-commit probe that suspends the pipeline until the test
/// releases it.
///
/// [entered] completes when the pipeline reached the probe — the
/// deterministic proof that the Apply is in flight and that its
/// draft copy is already taken. [release] lets the write proceed, or
/// the probe answers with a host [Rejection] when [vetoOnRelease] is
/// set. Every wait is on a `Completer`: no timer is
/// involved at any point.
final class _SuspendedProbe {
  _SuspendedProbe({this.vetoOnRelease = false});

  /// Whether releasing answers with a host veto instead of a pass.
  final bool vetoOnRelease;

  final Completer<void> _gate = Completer<void>();

  /// Completes when the pipeline called the probe.
  final Completer<void> entered = Completer<void>();

  /// The probe body for [AisetService.onProbeChanges].
  Future<Object?> call(
      Object? before, Object? after, List<String> changedPaths) async {
    if (!entered.isCompleted) entered.complete();
    await _gate.future;
    if (vetoOnRelease) {
      return const Rejection([
        AisetIssue(
            rule: 'probe_veto', path: '/volume', message: 'The host vetoes this change'),
      ]);
    }
    return null;
  }

  /// Lets every call suspended on this probe continue.
  void release() {
    if (!_gate.isCompleted) _gate.complete();
  }
}

/// The store double: the real memory store, plus the write log the
/// retirement assertions count and the forced `uncertain` outcome the
/// amendment-8 branch needs.
final class _RecordingStore implements AisetStorage {
  final AisetMemoryStorage _inner = AisetMemoryStorage(initialText: kDocument);

  /// The candidates the store accepted, in write order.
  final List<String> committed = [];

  /// Every conditional-write attempt, committed or not.
  int casCalls = 0;

  /// Answer the NEXT [compareAndSwap] with `uncertain`: the adapter
  /// cannot tell whether its bytes landed.
  bool uncertainNextCas = false;

  @override
  AisetStorageCapabilities get capabilities => _inner.capabilities;

  @override
  Future<AisetStoredDocument> read() => _inner.read();

  @override
  Future<AisetCommitResult> compareAndSwap({
    required String expectedRevision,
    required String sourceText,
  }) async {
    casCalls++;
    if (uncertainNextCas) {
      uncertainNextCas = false;
      return const AisetCommitResult(
        AisetCommitStatus.uncertain,
        detail: 'the adapter cannot tell whether the write landed',
        report: CommitReport(
            committed: false, revision: null, uncertain: true, detail: 'landing unknown'),
      );
    }
    final result =
        await _inner.compareAndSwap(expectedRevision: expectedRevision, sourceText: sourceText);
    if (result.isCommitted) committed.add(sourceText);
    return result;
  }

  @override
  Future<AisetCommitResult> createIfAbsent(String sourceText) => _inner.createIfAbsent(sourceText);

  /// The stored bytes, for the "what is on disk now" assertions.
  String? get text => _inner.text;
}

/// One test runtime: the store double and the service over it.
final class _Runtime {
  final _RecordingStore store = _RecordingStore();
  late AisetService service;
}
