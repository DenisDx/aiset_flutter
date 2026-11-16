/// Finding R2-05 (`TODO.md` T-61) at the service level: the delivery of
/// a committed write to subscriptions and post-commit observers runs
/// AFTER the write gate is released, never inside it.
///
/// The bug was structural. `_commit` ran the delivery as its last
/// step and `_commit` itself ran inside `_awaitWrite`, so the saving call
/// held the service's one write lock while it waited for a host listener. A
/// listener that reacts the way the documented host pattern reacts — read the
/// new state, write another path — therefore waited for a lock the call that
/// notified it still held:
///
/// * with `callbackTimeout: null` (the port's documented "bounds nothing")
///   the two futures wait on each other forever;
/// * with the default 30-second bound the outer save stalls the whole
///   bound, the listener's write is cancelled at the bound and lands
///   (if at all) only after the saving call has already answered, and
///   the only trace is a `callback_failed` audit record.
///
/// What the fix moved and what it deliberately did not:
///
/// * the recheck, the conditional write, the application handler,
///   the active-revision bookkeeping and the AUDIT of the commit stay
///   inside the gate — DECISION(notify-gate): an audit record is a
///   storage-adjacent fact about an established commit and the sink is
///   synchronous, so it can neither stall nor re-enter the pipeline; moving it
///   would only reorder the host's audit trail against a concurrent writer's
///   own `operations` record;
/// * ONLY the listener delivery leaves: `_commit` returns the prepared
///   notification and `applyOperations` awaits it after the gate, still
///   inside its own Future, so the external order "the notifications of a
///   save are delivered before that save's Future completes" is unchanged.
///
/// Anti-vacuity. Every expectation here was captured by
/// EXECUTING the path, and each note says what the UNFIXED code answers:
/// the reentrancy cases hang (their own hard bound turns the
/// hang into the failure you see) or answer only after burning the full
/// callback bound with a `callback_failed` record; the
/// gate-release case answers `[listener:start, listener:end,
/// concurrent:done]` because the concurrent write queues behind the slow
/// listener. The ordering and audit pins pass on both revisions ON
/// PURPOSE: they pin the contract the fix had to preserve, so a
/// later refactor that moves too much (audit, or delivery after the answer)
/// fails here.
///
/// Hermetic: no Python, no `AISET_PYTHON_BASELINE`. The reviewer's
/// reproductions are probes p5, p6 and p10 of the R2 evidence set
/// (`/tmp/dev-probe/r2/probe/bin/`, 2026-11-14).
library;

import 'dart:async';

import 'package:aiset_core/aiset_core.dart';
import 'package:test/test.dart';

/// The document id every case registers under.
const String notifyDocument = 'cfg';

/// Two independent `live` int paths, so a listener can write one path while
/// the saving call writes the other and neither batch invalidates the
/// descriptor.
const String kNotifyDescriptor = '''
{ descriptor_version: "1.0", root: { type: "object",
    children: { a: { type: "int", apply: "live" },
                b: { type: "int", apply: "live" } } } }
''';

/// The stored bytes before any case runs.
const String kNotifySource = '{ a: 1, b: 1 }';

/// `set /a 2`, the write every case saves.
const AisetOperation saveA =
    AisetOperation(kind: AisetOperationKind.set, path: '/a', valueText: '2');

/// `set /b 9`, the write a reentrant listener performs in reaction.
const AisetOperation reactOnB =
    AisetOperation(kind: AisetOperationKind.set, path: '/b', valueText: '9');

/// The per-case bound. A regression here HANGS (the deadlock)
/// or stalls to the callback bound (the cancellation); the framework timeout
/// turns a hang into a failed test instead of a wedged CI run, and every
/// case below finishes in well under a second on the fixed code.
const Timeout kCaseTimeout = Timeout(Duration(seconds: 30));

/// One wired case: the memory store, the service over it, and the audit log
/// it fills.
///
/// The audit records are kept because two of the pins read them: a
/// `callback_failed` record is exactly the silent cancellation the
/// bug produced, and the position of the commit's `operations` record relative
/// to a delivery is the DECISION(notify-gate) this file pins.
final class _NotifyHarness {
  /// Builds the service with [callbackTimeout]; the default is
  /// the production bound.
  _NotifyHarness({this.callbackTimeout = const Duration(seconds: 30)})
      : audit = <(String, Map<String, Object?>)>[] {
    service = AisetService(
      callbackTimeout: callbackTimeout,
      audit: (name, payload) => audit.add((name, Map<String, Object?>.of(payload))),
    )..register(AisetDocumentRegistration(
        documentId: notifyDocument,
        storage: storage,
        descriptorSource: kNotifyDescriptor,
      ));
  }

  /// The store the pipeline writes through.
  final AisetMemoryStorage storage = AisetMemoryStorage(initialText: kNotifySource);

  /// The service under test.
  late final AisetService service;

  /// Every audit record the service emitted, in order.
  final List<(String, Map<String, Object?>)> audit;

  /// The bound on every host callback, or `null` when it bounds nothing.
  final Duration? callbackTimeout;

  /// The fully-permitted local principal.
  Principal get principal => Principal.demo();

  /// The revision pair of the stored state, as a client reads it.
  Future<RevisionPair> pair() => service.revisionPair(notifyDocument, principal: principal);

  /// The audit record names, in order.
  List<String> get auditNames => [for (final record in audit) record.$1];

  /// Saves [operation] at [path] through the pipeline.
  Future<AisetWriteResult> save(AisetOperation operation) async =>
      service.applyOperations(notifyDocument, [operation],
          expected: await pair(), principal: principal);

  /// The stored int at [pointer], read back through the pipeline.
  Future<Object?> valueAt(String pointer) async {
    final result = await service.get(notifyDocument, pointer, principal: principal);
    return result.storedValue;
  }
}

void main() {
  group('a committed write delivers its notifications outside the gate',
      () {
    test('a reentrant listener that writes the same document completes: '
        'no hang, no cancellation, and its write has landed before the '
        'saving call answers', () async {
      // THE deadlock case, with the bound the port documents as
      // "bounds nothing". Pre-fix the saving call holds the gate inside
      // `_commit` and waits for the listener, and the listener
      // waits for that same gate: neither Future can advance, so the outer
      // `.timeout` below is what fails the test. Post-fix the listener's
      // write acquires a gate the saving call has already released.
      final harness = _NotifyHarness(callbackTimeout: null);
      final listenerWrites = <AisetWriteResult>[];
      final listenerSawRevision = <String>[];
      var reacted = false;
      harness.service.subscribe(notifyDocument, ['/a'], (event) async {
        if (reacted) return; // One reaction per case; no recursion.
        reacted = true;
        // The documented host pattern: read the new state, react with a write.
        listenerSawRevision.add((await harness.service.load(notifyDocument,
                principal: harness.principal))
            .sourceRevision);
        listenerWrites.add(await harness.save(reactOnB));
      }, principal: harness.principal);

      final result = await harness
          .save(saveA)
          .timeout(const Duration(seconds: 5),
              onTimeout: () => throw StateError(
                  'DEADLOCK: the outer save never completed, because '
                  'its notification still runs inside the write gate its own '
                  'commit holds (R2-05)'));

      expect(result.stored, isTrue, reason: '${result.failure}');
      expect(reacted, isTrue, reason: 'the listener ran at all');
      expect(listenerWrites, hasLength(1));
      expect(listenerWrites.single.stored, isTrue,
          reason: 'the listener\'s own write is refused nothing: '
              '${listenerWrites.single.failure}');
      expect(await harness.valueAt('/a'), 2, reason: 'the saving call\'s path');
      expect(await harness.valueAt('/b'), 9,
          reason: 'the listener\'s write landed BEFORE the saving call answered');
      expect(harness.auditNames, isNot(contains('callback_failed')),
          reason: 'nothing was cancelled by a callback bound: the listener '
              'was never waiting on a held lock');
    }, timeout: kCaseTimeout);

    test('the write gate is already released while a listener runs: a '
        'concurrent save commits during the delivery, not after it',
        () async {
      // The mechanism, isolated: no reentrancy, only a slow
      // listener and a second writer. Pre-fix the second write queues behind
      // the lock the slow listener holds, so `listener:end` precedes
      // `concurrent:done` in the log below. Post-fix the gate is free the
      // moment the commit is done, and the concurrent save lands while
      // the listener is still mid-delivery.
      final harness = _NotifyHarness();
      final order = <String>[];
      final listenerStarted = Completer<void>();
      harness.service.subscribe(notifyDocument, ['/a'], (event) async {
        order.add('listener:start');
        if (!listenerStarted.isCompleted) listenerStarted.complete();
        await Future<void>.delayed(const Duration(milliseconds: 120));
        order.add('listener:end');
      }, principal: harness.principal);

      final saving = harness.save(saveA);
      await listenerStarted.future.timeout(const Duration(seconds: 5),
          onTimeout: () => throw StateError('the listener never ran'));

      final concurrent = await harness.save(reactOnB);
      order.add('concurrent:done');
      expect(concurrent.stored, isTrue, reason: '${concurrent.failure}');

      // The saving call answers only once its own delivery finished,
      // so awaiting it is what records `listener:end` in the log.
      final saved = await saving;
      expect(saved.stored, isTrue, reason: '${saved.failure}');

      expect(order, ['listener:start', 'concurrent:done', 'listener:end'],
          reason: 'the concurrent save committed WHILE the delivery was in '
              'progress; a log ending in [..., listener:end, '
              'concurrent:done] means the gate still wraps the listeners');
      expect(await harness.valueAt('/a'), 2);
      expect(await harness.valueAt('/b'), 9);
    }, timeout: kCaseTimeout);

    test('with a SHORT callback bound the save answers inside bounded time, '
        'the listener\'s write still lands, and no callback is '
        'cancelled', () async {
      // The same reentrancy under the DEFAULT-shaped bound, scaled
      // to a test: pre-fix the outer save stalls the entire bound and
      // the listener's write is cancelled at it (a `callback_failed`
      // subscription record, and a second write that races
      // behind the already-answered save). Post-fix neither happens.
      final harness = _NotifyHarness(callbackTimeout: const Duration(milliseconds: 250));
      final listenerWrites = <AisetWriteResult>[];
      var reacted = false;
      harness.service.subscribe(notifyDocument, ['/a'], (event) async {
        if (!reacted) {
          reacted = true;
          listenerWrites.add(await harness.save(reactOnB));
        }
      }, principal: harness.principal);

      final watch = Stopwatch()..start();
      final result = await harness.save(saveA);
      final elapsed = watch.elapsed;

      expect(result.stored, isTrue, reason: '${result.failure}');
      expect(elapsed, lessThan(const Duration(milliseconds: 250)),
          reason: 'the save did not consume the callback bound waiting for '
              'its own listener (stall)');
      expect(listenerWrites, hasLength(1));
      expect(listenerWrites.single.stored, isTrue,
          reason: '${listenerWrites.single.failure}');
      expect(await harness.valueAt('/b'), 9,
          reason: 'the listener\'s write is part of the state the save answers with');
      expect(harness.auditNames, isNot(contains('callback_failed')),
          reason: 'the listener was delivered, not cancelled');
    }, timeout: kCaseTimeout);
  });

  group('the delivery contract the fix had to preserve', () {
    test('a listener observes the COMMITTED state: its own read reports the '
        'revision the event announces', () async {
      // Pin, not proof: the fixed and the unfixed code both
      // deliver after the commit updated the cached state, and this
      // case fails the moment a refactor delivers a
      // notification BEFORE the state is committed — which is the
      // one ordering mistake the gate-boundary change could introduce.
      final harness = _NotifyHarness();
      final observed = <(String event, String loaded, Object? a)>[];
      harness.service.subscribe(notifyDocument, ['/a'], (event) async {
        final snapshot =
            await harness.service.load(notifyDocument, principal: harness.principal);
        final a = await harness.service
            .get(notifyDocument, '/a', principal: harness.principal);
        observed.add((event.revision, snapshot.sourceRevision, a.storedValue));
      }, principal: harness.principal);

      final result = await harness.save(saveA);
      expect(observed, hasLength(1));
      final (eventRevision, loadedRevision, aValue) = observed.single;
      expect(eventRevision, result.revision,
          reason: 'the event names the revision the save stored');
      expect(loadedRevision, result.revision,
          reason: 'a read from inside the listener sees the new revision');
      expect(aValue, 2, reason: 'and the new value, not the source it replaced');
    }, timeout: kCaseTimeout);

    test('the commit\'s audit record precedes the delivery: audit stays '
        'inside the gate (DECISION(notify-gate))', () async {
      // Pin of the deliberate half of the split. The audit of the commit
      // is a storage-adjacent fact about an established write and the sink is
      // synchronous, so it did NOT move out with the listeners; a host that
      // correlates its audit trail with its notifications still sees the
      // `operations` record first.
      final harness = _NotifyHarness();
      final auditAtDelivery = <List<String>>[];
      harness.service.subscribe(notifyDocument, ['/a'], (event) async {
        auditAtDelivery.add(List<String>.of(harness.auditNames));
      }, principal: harness.principal);

      final result = await harness.save(saveA);
      expect(result.stored, isTrue, reason: '${result.failure}');
      expect(auditAtDelivery, hasLength(1));
      expect(auditAtDelivery.single, contains('operations'),
          reason: 'the commit was audited before the listener ran');
      expect(harness.auditNames.last, 'operations',
          reason: 'and the delivery added no audit record of its own for a '
              'listener that succeeded');
    }, timeout: kCaseTimeout);

    test('three sequential slow listeners are all delivered and the save '
        'still answers: latency is the sum of the listeners, never a hang', () async {
      // The documented delivery order is sequential
      // (SubscriptionRegistry.active), and the fix keeps it
      // that way outside the gate: three listeners of [delay] each cost the
      // save about three times [delay] and nothing else. This
      // is a bounded-time pin, so the delays are small and the bound is
      // generous: what must NOT happen is the save waiting on a
      // lock its own delivery holds.
      const delay = Duration(milliseconds: 40);
      final harness = _NotifyHarness(callbackTimeout: const Duration(seconds: 5));
      var delivered = 0;
      for (var i = 0; i < 3; i++) {
        harness.service.subscribe(notifyDocument, ['/a'], (event) async {
          await Future<void>.delayed(delay);
          delivered++;
        }, principal: harness.principal);
      }

      final watch = Stopwatch()..start();
      final result = await harness.save(saveA);
      final elapsed = watch.elapsed;

      expect(result.stored, isTrue, reason: '${result.failure}');
      expect(delivered, 3, reason: 'every listener got the event');
      expect(elapsed, greaterThanOrEqualTo(delay),
          reason: 'the delivery really did await the listeners');
      expect(elapsed, lessThan(const Duration(seconds: 5)),
          reason: 'and the save completed: 3 x ${delay.inMilliseconds}ms of '
              'listener time costs the save about that much '
              'latency, and no more than that');
    }, timeout: kCaseTimeout);

    test('a post-commit observer is delivered before the save answers, and a '
        'failing observer still only reaches the audit', () async {
      // The other consumer of the moved delivery, and the
      // regression guard for the "before the caller's Future completes"
      // half of the contract: had the delivery been moved out of
      // `applyOperations` ENTIRELY (fire-and-forget), the observer below
      // would not have run yet when the save answered.
      final harness = _NotifyHarness();
      final observedEvents = <Map<String, Object?>>[];
      harness.service
        ..onAfterSave((previous, current, event) {
          observedEvents.add(Map<String, Object?>.of(event));
          throw StateError('observer blew up');
        })
        ..onAfterSave((previous, current, event) {
          observedEvents.add({'second': event['revision']});
        });

      final result = await harness.save(saveA);
      expect(result.stored, isTrue,
          reason: 'a committed file is never presented as unsaved by a '
              'broken observer: ${result.failure}');
      expect(observedEvents, hasLength(2),
          reason: 'both observers ran inside the save\'s own Future');
      expect(observedEvents.first['revision'], result.revision);
      expect(observedEvents.last['second'], result.revision);
      final failures = harness.audit
          .where((record) => record.$1 == 'callback_failed')
          .toList();
      expect(failures, hasLength(1),
          reason: 'the failing observer is reported to the sink once, and the '
              'healthy observer behind it is still delivered');
      expect(failures.single.$2['callback'], 'after_save');
      expect(failures.single.$2['outcome'], 'failed');
    }, timeout: kCaseTimeout);
  });
}
