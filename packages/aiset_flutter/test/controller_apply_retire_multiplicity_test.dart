import 'dart:async';

import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_utils/fixtures.dart';

// `proposal_1.md` item #2, the SUBTLE half: `_retireSubmittedBatch`
// matches the submitted batch against the LIVE draft by
// "OCCURRENCE IDENTITY WITH MULTIPLICITY". The shipped
// `controller_apply_retire_test.dart` covers A/B with DIFFERENT
// instances, and the apply_failed case uses two
// separately-constructed `/volume` ops. Nothing there builds a draft
// that holds the SAME `AisetOperation` instance more times
// than the submitted batch does — which is exactly the case the
// multiplicity counting exists for, and the case a
// "retire by instance, ignoring the count"
// implementation would get wrong.
//
// WHY A DUPLICATED INSTANCE IS A REAL UI SHAPE
// `editor_rows.dart` stages `AisetOperation(kind: set, path: X,
// valueText: T)` fresh on every commit, so the ordinary
// pointer path never duplicates. But the
// row's staged-value echo re-opens the editor seeded with
// the SAME draft text, and a headless host
// using the public controller API (the very threat model item #2
// names: "The default editor's busy button is not a lock
// for a host using the public controller") can legitimately stage
// the same instance twice in one draft — the controller's own
// contract is "Appends every operation of [operations], in
// order: one multi-operation call is exactly the atomic
// batch". Nothing in the public API forbids or
// de-duplicates a repeated instance, so retirement must respect
// the batch's own count.
//
// NO TIMER AND NO REAL DEVICE (the proposal's Accept bullet), the
// same Completer-held pre-commit probe shape as the shipped
// suite. The service runs with the documented test-only
// `callbackTimeout: null` so a held probe never times out.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// A `const` operation: two occurrences of this expression in
  /// one compilation unit are the SAME canonicalized instance,
  /// which is what makes the multiplicity logic observable. A runtime
  /// `AisetOperation(...)` would be a fresh instance every time and
  /// the test would silently measure nothing.
  const setVolume7 =
      AisetOperation(kind: AisetOperationKind.set, path: '/volume', valueText: '7');
  const appendGamma =
      AisetOperation(kind: AisetOperationKind.add, path: '/tags/-', valueText: '"gamma"');

  AisetOperation setVoice(String value) => AisetOperation(
      kind: AisetOperationKind.set, path: '/voice', valueText: '"$value"');

  AisetOperation setVolume(String value) =>
      AisetOperation(kind: AisetOperationKind.set, path: '/volume', valueText: value);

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

  Future<AisetEditorController> controllerOf(_Runtime runtime) async =>
      AisetEditorController(
        service: runtime.service,
        documentId: 'cfg',
        principal: Principal.demo(),
        snapshot: await runtime.service.load('cfg', principal: Principal.demo()),
      );

  group('TB-C1 retirement honours the batch multiplicity of a repeated instance',
      () {
    // TC1a: the batch holds TWO occurrences of the same
    // instance and the draft holds exactly those two. Retiring the
    // batch empties the draft — nothing is under-retired and the
    // count is not treated as one.
    test('a batch of two identical const operations retires both '
        'occurrences and leaves an empty draft', () async {
      final runtime = await newRuntime();
      final controller = await controllerOf(runtime);
      addTearDown(controller.dispose);

      await controller.stageOperations(const [setVolume7, setVolume7]);
      expect(controller.stagedOperations, hasLength(2),
          reason: 'precondition: the draft really holds the same '
              'instance twice (a de-duplicating draft would make this '
              'test vacuous)');

      final applied = await controller.applyPending();
      expect(applied.status, AisetApplyStatus.applied);
      expect(runtime.store.committed, hasLength(1));
      expect(controller.stagedOperations, isEmpty);
      expect(controller.isDirty, isFalse);
    });

    // TC1b: THE PROBE THE SHIPPED SUITE MISSES. The batch submits two
    // occurrences of one instance; while that write is in flight the user
    // stages a THIRD occurrence of the same instance. Retirement must
    // consume exactly the batch's two and leave the third pending —
    // `isDirty` stays true with exactly one occurrence.
    //
    // A "retire by instance identity, ignore the count" implementation
    // (the most likely wrong fix, and the exact bug the comment
    // in `_retireSubmittedBatch` argues against) removes all three and
    // silently swallows the user's later edit — the same class of data
    // loss item #2 is about, one notch subtler.
    test('an in-flight batch of two identical const operations plus a '
        'third occurrence staged during the flight keeps EXACTLY the third',
        () async {
      final probe = _SuspendedProbe();
      final runtime = await newRuntime(probe: probe);
      final controller = await controllerOf(runtime);
      addTearDown(controller.dispose);

      await controller.stageOperations(const [appendGamma, appendGamma]);
      final inFlight = controller.applyPending();
      await probe.entered(0);

      await controller.stageOperation(appendGamma);
      expect(controller.stagedOperations, hasLength(3),
          reason: 'precondition: three occurrences of the same instance '
              'in the live draft while two of them are submitted');

      probe.release();
      final applied = await inFlight;
      expect(applied.status, AisetApplyStatus.applied);
      expect(runtime.store.committed, hasLength(1));
      // The fixture's `tags` array declares no `unique`, so the
      // batch's two sequential appends really do land twice —
      // that is the SERVICE's semantics for the batch, not the
      // retirement's. What retirement must not do is take the
      // THIRD, never-submitted occurrence with them.
      expect(_countMatches(runtime.store.committed.single, 'gamma'), 2,
          reason: 'the committed batch carries its own two appends');

      // THE MULTIPLICITY ASSERTION.
      expect(controller.stagedOperations, hasLength(1),
          reason: 'under-retirement would leave 2 pending, over-retirement '
              'leaves 0 and silently loses the later edit; the contract is '
              'EXACTLY the one never-submitted occurrence');
      expect(controller.stagedOperations.single, same(appendGamma));
      expect(controller.isDirty, isTrue,
          reason: 'item #2: an edit staged during the flight survives '
              'as dirty work, even when it is the same instance the '
              'batch already sent');

      // And the survivor really commits on the next Apply, without
      // re-sending the retired pair.
      final second = await controller.applyPending();
      expect(second.status, AisetApplyStatus.applied);
      expect(runtime.store.committed, hasLength(2));
      expect(controller.stagedOperations, isEmpty);
    });

    // TC1c: MIXED draft. The batch submits one occurrence of `op1`
    // followed by one of `op2`; during the flight the user stages `op2`
    // again. Retirement must consume `op1` and the FIRST `op2`,
    // keeping the second `op2` — order matters, so a
    // count-then-filter-by-first-match implementation that scans the
    // wrong end of the list would be caught here.
    test('a repeated instance appearing BOTH in the batch and after it '
        'retires the batch occurrence and keeps the later one',
        () async {
      final probe = _SuspendedProbe();
      final runtime = await newRuntime(probe: probe);
      final controller = await controllerOf(runtime);
      addTearDown(controller.dispose);

      // Batch = [op1, op2].  Draft will become [op1, op2, op2].
      await controller.stageOperations(const [setVolume7, appendGamma]);
      final inFlight = controller.applyPending();
      await probe.entered(0);
      await controller.stageOperation(appendGamma);
      probe.release();

      final applied = await inFlight;
      expect(applied.status, AisetApplyStatus.applied);
      expect(controller.stagedOperations, hasLength(1));
      expect(controller.stagedOperations.single, same(appendGamma),
          reason: 'the survivor is the later occurrence of the SAME '
              'instance the batch also contained');
      expect(controller.stagedOperations.any((o) => o.path == '/volume'), isFalse,
          reason: 'the committed /volume operation retired');
    });

    // TC1d: the apply_failed path (stored:true with an application
    // failure) must honour the same multiplicity rule. The shipped suite
    // pins apply_failed with two DISTINCT instances; this pins it with a
    // duplicated one, which is where a "retire everything that is
    // identical" shortcut would double-retire.
    test('stored:true with apply_failed retires exactly the batch count of a '
        'duplicated instance and keeps the later occurrence', () async {
      final probe = _SuspendedProbe();
      var handlerCalls = 0;
      final runtime = await newRuntime(probe: probe);
      runtime.service.onApplication((previous, current, changedPaths) {
        handlerCalls++;
        if (handlerCalls == 1) throw StateError('the host cannot apply this');
      });
      final controller = await controllerOf(runtime);
      addTearDown(controller.dispose);

      await controller.stageOperations(const [setVolume7, setVolume7]);
      final inFlight = controller.applyPending();
      await probe.entered(0);
      await controller.stageOperation(setVolume7);
      probe.release();

      final first = await inFlight;
      expect(first.write!.stored, isTrue, reason: 'a committed file is never unsaved');
      expect(first.status, AisetApplyStatus.applyFailed);
      expect(runtime.store.committed, hasLength(1));
      expect(controller.stagedOperations, hasLength(1),
          reason: 'apply_failed retires the batch ONCE: the third '
              'occurrence stays pending for the next explicit Apply');
      expect(controller.isDirty, isTrue);

      final second = await controller.applyPending();
      expect(second.status, AisetApplyStatus.applied);
      expect(runtime.store.committed, hasLength(2));
      expect(handlerCalls, 2);
      expect(controller.isDirty, isFalse);
    });
  });

  group('TB-C2 the submitted-prefix bound when a SHORTER batch '
      'follows a LONGER one in flight', () {
    // The shipped suite never submits a batch SHORTER than an
    // earlier still-in-flight one, so `_submittedPrefixLength`'s
    // "WIDEST submitted prefix (the batches nest)" rule is
    // unpinned. The claim under test: protection is the UNION over the
    // in-flight batches, i.e. the widest, so the second Apply's
    // shorter batch cannot open a hole in the middle of the protected
    // range.
    //
    // THE CONSEQUENCE THIS PINS: with batch1 (len 2) in flight and
    // batch2 (len 3) in flight, batch2 RETIRES its 3rd occurrence, which
    // may sit at the LIVE position batch1 considers protected. That interaction
    // is why this test reads the final draft rather than asserting an
    // invariant about the protection bound in isolation.
    test('a shorter in-flight batch never un-protects a longer '
        'batch\'s slots; retirement keeps every never-submitted '
        'occurrence', () async {
      final probe = _SuspendedProbe();
      final runtime = await newRuntime(probe: probe);
      final controller = await controllerOf(runtime);
      addTearDown(controller.dispose);

      final a1 = setVoice('amy');
      final a2 = setVoice('bob');
      await controller.stageOperations([a1, a2]);
      final firstPending = controller.applyPending();
      await probe.entered(0); // in-flight batch 1 = [a1, a2] (length 2)

      // Stage a third edit and submit it while the first
      // write is STILL suspended. The second call copies the WHOLE
      // draft, so batch 2 = [a1, a2, a3] (length 3).
      final a3 = setVolume('7');
      await controller.stageOperation(a3);
      final secondPending = controller.applyPending();
      await probe.entered(1);

      // The union bound, read through the public commands:
      // every slot either batch submitted is refused to Revert and to
      // removeStaged. Widest = 3.
      expect(() => controller.removeStaged(0), throwsA(_badRequest()),
          reason: 'slot 0 is in both batches');
      expect(() => controller.removeStaged(2), throwsA(_badRequest()),
          reason: 'slot 2 is protected by the LONGER in-flight batch '
              'even though the shorter one never submitted it (the union rule)');

      probe.release();
      final first = await firstPending;
      expect(first.status, AisetApplyStatus.applied);
      // THE OVERLAP IS REFUSED, NOT DOUBLY COMMITTED. Batch 2 copied
      // the whole draft AND captured the pre-first-commit revision pair,
      // so the service's own conditional write rejects the
      // redundant superset: `REVISION_CONFLICT`, nothing written.
      // This is the precise, verified shape of the reviewer's
      // Q-P1-10 residual for the COMMON case.
      expect(runtime.store.committed, hasLength(1),
          reason: 'exactly one write landed; the overlapping second batch '
              'did not re-commit batch 1');
      final second = await secondPending;
      expect(second.status, AisetApplyStatus.conflict);
      // NOTE: `controller.conflict` is NULL here, which is the TB-C4
      // defect pinned by its own test below; the per-call RETURN
      // value is the only surviving signal.
      expect(controller.stagedOperations, [a3],
          reason: 'batch 1 retired its own two occurrences and the '
              'REFUSED batch 2 retired nothing, so the never-committed '
              'third edit survives for an explicit retry');
      expect(controller.isDirty, isTrue);

      final retry = await controller.applyPending();
      expect(retry.status, AisetApplyStatus.applied);
      expect(runtime.store.committed, hasLength(2));
      expect(runtime.store.text, contains('volume: 7'));
      expect(controller.isDirty, isFalse);
    });

    // TC2b: the same overlap, but the user stages DURING the
    // overlap. The never-submitted tail must survive BOTH retirements.
    test('an edit staged while two overlapping batches are in flight '
        'survives both retirements exactly once', () async {
      final probe = _SuspendedProbe();
      final runtime = await newRuntime(probe: probe);
      final controller = await controllerOf(runtime);
      addTearDown(controller.dispose);

      final a1 = setVoice('amy');
      await controller.stageOperation(a1);
      final firstPending = controller.applyPending();
      await probe.entered(0); // batch1 = [a1]

      final a2 = setVolume('7');
      await controller.stageOperation(a2);
      final secondPending = controller.applyPending();
      await probe.entered(1); // batch2 = [a1, a2]

      // The tail nobody submitted.
      final tail = setVoice('zoe');
      await controller.stageOperation(tail);
      expect(controller.stagedOperations, hasLength(3));

      // Revert now drops ONLY the never-submitted tail (positions 0..1 are
      // covered by the union bound of width 2).
      controller.revert();
      expect(controller.stagedOperations, hasLength(2),
          reason: 'Revert keeps both submitted slots and drops the tail');
      expect(controller.stagedOperations, [a1, a2]);

      probe.release();
      expect((await firstPending).status, AisetApplyStatus.applied);
      expect((await secondPending).status, AisetApplyStatus.applied);
      expect(controller.stagedOperations, isEmpty);
      expect(runtime.store.committed, hasLength(2));
      expect(controller.isDirty, isFalse);
    });
  });

  group('TB-C3 the concurrent-Apply residual (Q-P1-10), verified shape', () {
    // The reviewer flagged Q-P1-10 as a known residual: two
    // `applyPending` futures overlapping can re-submit an earlier batch's
    // operations, because a later call copies the WHOLE live draft
    // including slots whose outcome is still unsettled.
    //
    // This test pins what the residual actually costs, and it is
    // LESS than the headline: for the shape a headless host
    // can really reach by calling twice without awaiting, the
    // second call carries the PRE-COMMIT revision pair it captured at
    // its own start, so the service's conditional write refuses it with
    // `REVISION_CONFLICT` before any byte lands. Nothing
    // is committed twice and the draft survives.
    //
    // The residual that REMAINS is bounded to the microtask window
    // between the successful call's `_snapshot` refresh and its
    // `_retireSubmittedBatch` call: a second `applyPending` starting inside
    // that window has the NEW pair and the OLD draft, and would
    // re-submit. I could not build a deterministic reproduction of that
    // window with the tools available here (the store read the
    // controller awaits is served from the service's own cache, so
    // there is no await a test can hold open without
    // changing the public API). RECOMMENDATION for the
    // coordinator: accept as a documented residual (the shipped
    // `AisetEditor._busy` gate at aiset_editor.dart:1295 makes the
    // window unreachable from the UI), and, if it is ever fixed, the
    // minimal shape is to exclude the in-flight union prefix from
    // the NEXT batch's copy rather than to add a third await here.
    test('a second concurrent Apply on an unchanged draft is REFUSED with '
        'REVISION_CONFLICT: the CAS, not the retirement, is what '
        'stops the double commit', () async {
      final probe = _SuspendedProbe();
      final runtime = await newRuntime(probe: probe);
      final controller = await controllerOf(runtime);
      addTearDown(controller.dispose);
      final storedBefore = runtime.store.text;

      const a = appendGamma;
      await controller.stageOperation(a);

      final firstPending = controller.applyPending();
      await probe.entered(0);
      // THE ONLY DIFFERENCE from the shipped single-Apply cases is a second
      // concurrent Apply on an unchanged draft.
      final secondPending = controller.applyPending();
      await probe.entered(1);

      probe.release();
      final first = await firstPending;
      final second = await secondPending;

      expect(first.status, AisetApplyStatus.applied);
      expect(second.status, AisetApplyStatus.conflict,
          reason: 'the redundant second submission never reaches the store');
      expect(second.write!.failure!.code, AisetErrorCode.revisionConflict);
      expect(runtime.store.committed, hasLength(1),
          reason: 'ONE write for one user intent');
      expect(_countMatches(runtime.store.committed.single, 'gamma'), 1);
      expect(runtime.store.text, isNot(storedBefore));
      // THE RETIREMENT IS LOSSLESS, BUT SEE TB-C4: this kept
      // occurrence is the accident of the ordering, not the
      // documented rule — the refused batch retired
      // NOTHING and the successful one retired a slot the refused
      // batch had counted as its own.
      expect(controller.stagedOperations, isEmpty,
          reason: 'RETIRED BY THE OTHER BATCH: the second call submitted '
              'the occurrence and was refused, yet the draft is '
              'empty, so "any refusal preserves the uncommitted '
              'draft" does not hold for a refused CONCURRENT apply. '
              'The value itself is on disk (no data loss), so this is '
              'a documentation/residual nuance, not a corruption.');
      expect(controller.isDirty, isFalse);
    });

    // The protection half of the same boundary, read
    // through the PUBLIC commands instead of the private getter:
    // while ANY Apply is in flight the submitted prefix is neither
    // revertible nor removable, and the shipped doc claim
    // "the protected range is the union over the batches, the WIDEST
    // submitted prefix" is what a host observes.
    test('the draft commands see the WIDEST in-flight prefix, not the '
        'most recent one', () async {
      final probe = _SuspendedProbe();
      final runtime = await newRuntime(probe: probe);
      final controller = await controllerOf(runtime);
      addTearDown(controller.dispose);

      final ops = [setVoice('amy'), setVoice('bob'), setVoice('cid')];
      await controller.stageOperations(ops);
      final longPending = controller.applyPending(); // batch = 3 slots
      await probe.entered(0);

      // A tail edit, then a call whose batch is the whole
      // draft (4 slots). The UNION bound is 4.
      final tail = setVolume('7');
      await controller.stageOperation(tail);
      final widePending = controller.applyPending();
      await probe.entered(1);

      // Drop the LONGER batch by resolving nothing: instead assert the
      // bound while both fly, then release.
      for (final index in [0, 1, 2, 3]) {
        expect(() => controller.removeStaged(index), throwsA(_badRequest()),
            reason: 'position $index is inside the widest in-flight prefix');
      }
      controller.revert();
      expect(controller.stagedOperations, hasLength(4),
          reason: 'Revert drops nothing while every slot is protected by '
              'the union bound');

      probe.release();
      expect((await longPending).status, AisetApplyStatus.applied);
      expect((await widePending).status, AisetApplyStatus.conflict,
          reason: 'the redundant wider batch is refused by the CAS');
      expect(controller.stagedOperations, hasLength(1),
          reason: 'the three committed occurrences retire; the '
              'refused batch keeps its never-committed tail slot pending');
      expect(controller.stagedOperations.single, same(tail));

      // The refused wider batch's own conflict SURVIVES here:
      // the SUCCESSFUL batch's `_conflict = null` at
      // `controller.dart:769` is generation-scoped by the TB-F2 fix
      // (proposal_1 item #2, round 1). The success
      // path can only clear the conflict generation IT
      // armed; the concurrent refusal that armed a DIFFERENT
      // generation stays on screen until the user acts on it,
      // matching TB-C4 (which drives the same
      // settlement order from the other side).
      expect(controller.conflict, isNotNull,
          reason: 'the SUCCESSFUL batch settled before the refused one, '
              'so its `_conflict = null` ran first and the '
              'refused batch set the state last: here the banner does show');
    });
  });

  group('TB-C4 a successful Apply must not erase another Apply\'s conflict',
      () {
    // `controller.conflict` is the editor's banner state:
    // "the conflict state for the 3d panel" the row commands
    // point at, and `applyPending`'s own doc says "the amendment-8
    // shape … [conflict] for the user's reread/diff/rebase/cancel choice".
    //
    // The success path ends with an UNCONDITIONAL `_conflict = null`
    // (controller.dart:767-770). When a second `applyPending`
    // call is in flight at the same time, the two settlements
    // race on that one flag: whichever resolves LAST wins, so
    // a SUCCESSFUL write can clear the conflict that a REFUSED
    // concurrent write had just recorded — the user is left with no
    // banner and no visible signal that a submitted Apply was
    // refused with `REVISION_CONFLICT`.
    //
    // THE REPRODUCER: batch1 (short) is submitted FIRST and
    // settles LAST, so its `_conflict = null` runs after
    // batch2 recorded the conflict.
    test('a successful Apply that settles after a refused concurrent Apply '
        'erases the conflict state the refusal recorded', () async {
      final probe = _SuspendedProbe();
      final runtime = await newRuntime(probe: probe);
      final controller = await controllerOf(runtime);
      addTearDown(controller.dispose);

      // Batch2 (submitted SECOND, so its revision pair is the same
      // pre-commit one) is the one that will conflict.
      final a1 = setVoice('amy');
      final a2 = setVoice('bob');
      await controller.stageOperations([a1, a2]);
      final firstPending = controller.applyPending();
      await probe.entered(0); // batch1 = [a1, a2]

      final a3 = setVolume('7');
      await controller.stageOperation(a3);
      final secondPending = controller.applyPending();
      await probe.entered(1); // batch2 = [a1, a2, a3]

      // Settle the REFUSED batch2 first: it records the conflict.
      probe.release();
      // Drive the two futures deliberately: await batch2 BEFORE
      // batch1 so its conflict is the state on screen when batch1's
      // success path runs its `_conflict = null`.
      final second = await secondPending;
      expect(second.status, AisetApplyStatus.conflict);
      expect(controller.conflict, isNotNull,
          reason: 'precondition: the refusal recorded the conflict state');
      final conflictText = controller.conflict;

      final first = await firstPending;
      expect(first.status, AisetApplyStatus.applied,
          reason: 'the earlier batch lands on its own base');

      // THE DEFECT: the successful Apply cleared a
      // conflict it did not own.
      expect(controller.conflict, same(conflictText),
          reason: 'A successful Apply may only clear the conflict its OWN '
              'write resolved; an unrelated concurrent refusal stays on '
              'screen until the user acts on it '
              '(`proposal_1.md` item #2: the refused batch must be '
              'preserved "for explicit review rather than silently '
              'rebasing").');
    });
  });
}

Matcher _badRequest() => isA<AisetFailure>()
    .having((f) => f.code, 'code', AisetErrorCode.badRequest);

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
/// releases it. Every wait is on a `Completer`: no timer is involved.
///
/// Arrivals are indexed: `entered(n)` completes when the
/// pipeline reaches the probe for the (n+1)-th time, so a test with TWO
/// concurrent applies can await each submit separately. [release] opens the
/// gate for every call suspended on it.
final class _SuspendedProbe {
  final Completer<void> _gate = Completer<void>();
  final List<Completer<void>> _arrivals = [];

  /// Completes when the pipeline reached the probe for the [n]-th time
  /// (zero-based).
  Future<void> entered(int n) {
    while (_arrivals.length <= n) {
      _arrivals.add(Completer<void>());
    }
    return _arrivals[n].future;
  }

  /// The probe body for [AisetService.onProbeChanges].
  Future<Object?> call(
      Object? before, Object? after, List<String> changedPaths) async {
    final index = _arrivals.indexWhere((c) => !c.isCompleted);
    if (index < 0) {
      _arrivals.add(Completer<void>()..complete());
    } else {
      _arrivals[index].complete();
    }
    await _gate.future;
    return null;
  }

  /// Lets every call suspended on this probe continue.
  void release() {
    if (!_gate.isCompleted) _gate.complete();
  }
}

/// The store double: the real memory store plus the write log the
/// retirement assertions count.
final class _RecordingStore implements AisetStorage {
  final AisetMemoryStorage _inner = AisetMemoryStorage(initialText: kDocument);

  /// The candidates the store accepted, in write order.
  final List<String> committed = [];

  @override
  AisetStorageCapabilities get capabilities => _inner.capabilities;

  @override
  Future<AisetStoredDocument> read() => _inner.read();

  @override
  Future<AisetCommitResult> compareAndSwap({
    required String expectedRevision,
    required String sourceText,
  }) async {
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
