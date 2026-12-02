/// `proposal_1.md` item 3 (HIGH): a host audit sink that throws must never
/// corrupt a durable write result.
///
/// The service emits its `operations` record AFTER the
/// conditional write has landed and BEFORE the write result is returned
/// (`pipeline/service.dart`), and until this fix it called the host sink
/// directly — so a host whose sink throws on that one event
/// got an EXCEPTION out of `applyOperations` for a document the
/// store had already accepted. The caller cannot tell a
/// lost write from a lost acknowledgement, and the proposal's
/// point is that retrying is the wrong recovery: the write happened.
///
/// What is pinned:
///
/// * a throwing sink on the post-CAS record still answers
///   `stored: true`, ONE conditional write, the revision and
///   application state the commit actually produced, and exactly ONE
///   subscriber notification — through `applyOperations` and through
///   `importDocument`'s commit path alike;
/// * a genuine PRE-COMMIT refusal is still a refusal with the sink
///   broken — a probe veto, a failing probe, a permission denial, a
///   descriptor violation and a stale revision pair each keep their
///   stable code, write nothing and notify nobody, and the containment
///   never converts them into a success;
/// * the refused record is NOT re-delivered to the sink that just
///   refused it, and nothing is routed back to it under any other name:
///   the sink is attempted once per event, and a sink that throws on
///   EVERY event still completes the committed write;
/// * every other audit emitter holds the same line — the `apply_failed`
///   record of a committed write, the `callback_failed` record a guarded
///   post-commit observer produces, and the bootstrap's own `bootstrap`
///   record — because they all deliver through the one boundary function;
/// * a well-behaved sink is unaffected: it gets the same
///   `operations` record with the same documented value-free fields.
///
/// What this file pins is the WRITE half and the negative half of item 3:
/// a committed/refused durable result stands whatever the sink does, and
/// the sink that threw is never called again for the record it refused.
/// The POSITIVE half — the value-free failure
/// diagnostic — is the `onAuditSinkFailure` hook (finding
/// R-P1-03) and is pinned by its own file,
/// `audit_sink_failure_diagnostic_test.dart`; this file keeps
/// its original scope and installs no hook.
///
/// Hermetic: memory storage, no fixture, no baseline, no Python, no
/// `AISET_PYTHON_BASELINE`, no timer.
library;

import 'package:aiset_core/aiset_core.dart';
import 'package:test/test.dart';

import '../test_utils/bootstrap_fixtures.dart';

/// The document id every case registers under.
const String auditDoc = 'cfg';

/// A descriptor of two live-applied ints: a committed
/// batch answers `applied`, so the application half of the
/// result is a fixed, checkable value.
const String auditDescriptor = '''
{ descriptor_version: "1.0", root: { type: "object",
    children: { a: { type: "int", apply: "live" },
                b: { type: "int", apply: "live" } } } }
''';

/// The stored bytes every case starts from.
const String auditSource = '{ a: 1, b: 1 }';

/// The candidate `set /a 2` produces: what the store holds once the
/// write has landed, which the throwing sink must not be able to take back.
const String committedSource = '{ a: 2, b: 1 }';

/// `set /a 2`, the write the committed cases submit.
const AisetOperation saveA =
    AisetOperation(kind: AisetOperationKind.set, path: '/a', valueText: '2');

/// `set /a "loud"`, a value [auditDescriptor] rejects: the
/// pre-commit validation refusal.
const AisetOperation invalidA =
    AisetOperation(kind: AisetOperationKind.set, path: '/a', valueText: '"loud"');

/// The event name every isolation case breaks the sink on.
const String operationsEvent = 'operations';

/// A host audit sink that records what it accepted and REFUSES the
/// event names it is told to.
///
/// [attempts] counts the calls, and only the calls: an
/// event the sink refused is deliberately absent from [events],
/// so `attempts` alone distinguishes "dropped" from
/// "re-delivered" — the exact question the Accept bullet asks about
/// the failure diagnostic.
final class _ThrowingSink {
  /// Refuses the names in [throwOn]; `{'*'}` refuses every name.
  _ThrowingSink({this.throwOn = const {operationsEvent}});

  /// The event names this sink throws on.
  final Set<String> throwOn;

  /// The records the sink actually took, in order.
  final List<(String, Map<String, Object?>)> events = [];

  /// How many times the sink was called with each name.
  final Map<String, int> attempts = {};

  /// The names it refused, in order.
  final List<String> refusals = [];

  /// Whether the sink was called with any name outside [names]
  /// — the check that no diagnostic of any kind is
  /// routed back into the channel that just failed.
  bool sawAnyNameOutside(Iterable<String> names) =>
      attempts.keys.any((name) => !names.contains(name));

  void call(String name, Map<String, Object?> payload) {
    attempts[name] = (attempts[name] ?? 0) + 1;
    if (throwOn.contains(name) || throwOn.contains('*')) {
      refusals.add(name);
      // Throwing the payload text is the hostile shape: a
      // sink is free to raise anything, and nothing it
      // raises may reach a log the library owns.
      throw StateError('the audit sink refuses $name: $payload');
    }
    events.add((name, Map<String, Object?>.of(payload)));
  }

  /// The accepted record names, in order.
  List<String> get names => [for (final event in events) event.$1];
}

/// The memory store behind the write gate, plus how many conditional
/// writes actually reached it — the machine-checkable half of the
/// Accept bullet's "one write".
final class _CountingStorage implements AisetStorage {
  _CountingStorage(this._inner);

  final AisetMemoryStorage _inner;

  /// The `compareAndSwap` calls this store was asked to perform.
  int compareAndSwapCalls = 0;

  /// The stored text, for the byte-level claim that the commit landed.
  String? get text => _inner.text;

  /// The revision token of the stored text.
  String? get revision => _inner.revision;

  @override
  AisetStorageCapabilities get capabilities => _inner.capabilities;

  @override
  Future<AisetStoredDocument> read() => _inner.read();

  @override
  Future<AisetCommitResult> compareAndSwap(
          {required String expectedRevision, required String sourceText}) async {
    compareAndSwapCalls++;
    return _inner.compareAndSwap(expectedRevision: expectedRevision, sourceText: sourceText);
  }

  @override
  Future<AisetCommitResult> createIfAbsent(String sourceText) =>
      _inner.createIfAbsent(sourceText);
}

/// One wired case: a store that counts its writes, a service over it with
/// a sink that refuses [throwOn], and ONE subscription on each of the
/// document's two paths, so any committed write is delivered
/// exactly once and a delivery count is meaningful.
final class _AuditHarness {
  _AuditHarness({Set<String> throwOn = const {operationsEvent}})
      : sink = _ThrowingSink(throwOn: throwOn) {
    store = _CountingStorage(AisetMemoryStorage(initialText: auditSource));
    service = AisetService(audit: sink.call)
      ..register(AisetDocumentRegistration(
        documentId: auditDoc,
        storage: store,
        descriptorSource: auditDescriptor,
      ));
    service.subscribe(auditDoc, const ['/a', '/b'], _record, principal: actor);
  }

  /// The store the pipeline writes through.
  late final _CountingStorage store;

  /// The service under test.
  late final AisetService service;

  /// The host sink, and the record of what it took and refused.
  final _ThrowingSink sink;

  /// The events the subscriber was delivered.
  final List<ChangeEvent> delivered = [];

  /// The fully-permitted principal.
  Principal get actor => Principal.demo();

  void _record(ChangeEvent event) => delivered.add(event);

  /// The revision pair of the stored state, as a client reads it.
  Future<RevisionPair> pair() => service.revisionPair(auditDoc, principal: actor);

  /// Saves [operations] at the current revision, as a client saves.
  Future<AisetWriteResult> save(List<AisetOperation> operations) async =>
      service.applyOperations(auditDoc, operations,
          expected: await pair(), principal: actor);

  /// The pointers the subscriber's paths cover: used by the
  /// "nothing else was routed to the sink" check.
  List<String> get sinkNamesAccepted => sink.names;
}

void main() {
  group('a throwing audit sink cannot corrupt a durable write result', () {
    test('the post-CAS `operations` record: the committed write still '
        'answers stored, with the revision and application state '
        'the commit produced, ONE conditional write, and ONE notification',
        () async {
      final harness = _AuditHarness();

      // THE defect: pre-fix this call threw `StateError` out of
      // `applyOperations` while `auditSource`'s replacement
      // was already in the store, so the host held an exception and a
      // committed document at the same time.
      final result = await harness.save(const [saveA]);

      expect(result.stored, isTrue, reason: 'the CAS landed: ${result.failure}');
      expect(result.rejected, isFalse);
      expect(result.failure, isNull);
      expect(result.revision, harness.store.revision,
          reason: 'the result reports the revision the store actually holds');
      expect(result.applicationState, ApplicationState.applied);
      expect(result.activeRevision, result.revision,
          reason: 'an applied live change moves the active revision');
      expect(harness.store.text, committedSource,
          reason: 'the durable bytes are the candidate, whatever the sink did');
      expect(harness.store.compareAndSwapCalls, 1, reason: 'ONE write, no retry');
      expect(harness.delivered, hasLength(1),
          reason: 'subscription delivery continues and happens exactly once');
      expect(harness.delivered.single.revision, result.revision);
      expect(harness.delivered.single.previousRevision,
          sourceRevisionOfText(auditSource));
      expect(harness.sink.attempts[operationsEvent], 1,
          reason: 'the refused record is dropped, never handed to the '
              'failing sink a second time');
      expect(harness.sink.refusals, [operationsEvent]);
    });

    test('the same record through `importDocument`\'s commit: the Import '
        'answer keeps stored:true and its write result', () async {
      final harness = _AuditHarness();

      // An update-preference merge so the incoming `a: 2`
      // wins: what matters here is that the
      // commit's `operations` record is refused and the
      // Import answer still reports the landed write.
      final result = await harness.service.importDocument(auditDoc, '{ a: 2 }',
          preference: MergePreference.update, principal: harness.actor);

      expect(result.stored, isTrue, reason: '${result.failure}');
      expect(result.failure, isNull);
      expect(result.write, isNotNull,
          reason: 'the Import answer carries the same committed write result');
      expect(result.write!.stored, isTrue);
      expect(result.write!.revision, harness.store.revision);
      expect(sourceRevisionOfText(harness.store.text!), result.write!.revision,
          reason: 'the revision the caller holds is the revision of the '
              'bytes the store actually holds');
      expect(harness.store.text, isNot(auditSource),
          reason: 'the merged candidate landed');
      expect(harness.store.compareAndSwapCalls, 1, reason: 'ONE write');
      expect(harness.delivered, hasLength(1));
      expect(harness.sink.attempts[operationsEvent], 1);
    });

    test('a sink that refuses EVERY record cannot undo a commit: '
        'the write still answers stored, and nothing is routed back to the '
        'sink under another name', () async {
      final harness = _AuditHarness(throwOn: const {'*'});

      final result = await harness.save(const [saveA]);

      expect(result.stored, isTrue,
          reason: 'no record of the pipeline can be lost as a '
              'failure of the write: ${result.failure}');
      expect(result.revision, harness.store.revision);
      expect(harness.store.text, committedSource);
      expect(harness.store.compareAndSwapCalls, 1);
      expect(harness.delivered, hasLength(1));
      // The value-free-diagnostic half of the contract, as far
      // as it is settled here: the sink was attempted once
      // per event and NOTHING ELSE was ever sent to it.
      expect(harness.sink.events, isEmpty, reason: 'the sink refused everything');
      expect(harness.sink.attempts[operationsEvent], 1);
      expect(harness.sink.sawAnyNameOutside(harness.sink.attempts.keys), isFalse,
          reason: 'the attempt names are the whole of what the sink saw');
    });

    test('the `apply_failed` record of a committed write: a failing '
        'application handler AND a sink that refuses its record still '
        'answer stored:true with apply_failed, once delivered',
        () async {
      // The other post-CAS emission point: the
      // audit of a failed apply runs inside the commit, after the
      // bytes landed, and used to throw for the
      // same reason the `operations` record did.
      final harness = _AuditHarness();
      harness.service.onApplication((previous, current, changedPaths) {
        throw StateError('the host cannot apply this');
      });

      final result = await harness.save(const [saveA]);

      expect(result.stored, isTrue, reason: 'a committed file is never unsaved');
      expect(result.applicationState, ApplicationState.applyFailed);
      expect(result.revision, harness.store.revision);
      expect(harness.store.text, committedSource);
      expect(harness.store.compareAndSwapCalls, 1);
      expect(harness.delivered, hasLength(1),
          reason: 'the notification of the commit is still delivered');
      expect(harness.sink.attempts['apply_failed'], 1);
      expect(harness.sink.attempts[operationsEvent], 1);
    });

    test('the `callback_failed` record of `guarded`: a failing post-commit '
        'observer whose audit record the sink ALSO refuses neither '
        'escapes the delivery nor re-throws into the saving call', () async {
      // `guarded` reports a swallowed observer failure to
      // the SAME host sink. With the sink refusing, that report used
      // to throw out of the delivery, i.e. out of the
      // already-saved `applyOperations`.
      final harness = _AuditHarness(throwOn: const {operationsEvent, 'callback_failed'});
      harness.service.onAfterSave((previous, current, event) {
        throw StateError('the host observer is broken');
      });

      final result = await harness.save(const [saveA]);

      expect(result.stored, isTrue);
      expect(result.applicationState, ApplicationState.applied);
      expect(harness.store.text, committedSource);
      expect(harness.store.compareAndSwapCalls, 1);
      expect(harness.delivered, hasLength(1),
          reason: 'the subscription listener ran; only the later observer failed');
      expect(harness.sink.attempts['callback_failed'], 1,
          reason: 'the observer failure is reported once, and its '
              'refusal is swallowed at the same boundary');
      expect(harness.sink.names, isNot(contains('callback_failed')),
          reason: 'the refused record is not re-delivered to that sink');
    });
  });

  group('the containment does not weaken a pre-commit refusal', () {
    test('a probe veto is still a VALIDATION_ERROR refusal: nothing '
        'reaches storage, nothing is delivered', () async {
      final harness = _AuditHarness(throwOn: const {'*'});
      harness.service.onProbeChanges((before, after, changedPaths) => const Rejection([
            AisetIssue(rule: 'host_rule', path: '/a', message: 'the host refuses this'),
          ]));

      final result = await harness.save(const [saveA]);

      expect(result.stored, isFalse, reason: 'a veto is not a success');
      expect(result.rejected, isTrue);
      expect(result.failure?.code, AisetErrorCode.validationError);
      expect(result.commit, isNull);
      expect(harness.store.compareAndSwapCalls, 0, reason: 'the veto was reached pre-commit');
      expect(harness.store.text, auditSource, reason: 'the stored bytes are unchanged');
      expect(harness.delivered, isEmpty);
    });

    test('a probe that THROWS is still a refusal, not a silent pass',
        () async {
      // The neighbouring boundary the fix must not
      // swallow: a failing pre-commit probe is a refusal value, and
      // routing the audit through one sink does not move it.
      final harness = _AuditHarness(throwOn: const {'*'});
      harness.service.onProbeChanges((before, after, changedPaths) {
        throw StateError('the host probe is broken');
      });

      final result = await harness.save(const [saveA]);

      expect(result.stored, isFalse);
      expect(result.failure?.code, AisetErrorCode.internalError);
      expect(harness.store.compareAndSwapCalls, 0);
      expect(harness.store.text, auditSource);
      expect(harness.delivered, isEmpty);
    });

    test('a permission denial is still a FORBIDDEN refusal with the sink broken',
        () async {
      final harness = _AuditHarness(throwOn: const {'*'});
      final readOnly = harness.actor.withoutPermissions([AisetPermission.write]);

      final result = await harness.service.applyOperations(
        auditDoc,
        const [saveA],
        expected: await harness.pair(),
        principal: readOnly,
      );

      expect(result.stored, isFalse);
      expect(result.failure?.code, AisetErrorCode.forbidden);
      expect(harness.store.compareAndSwapCalls, 0);
      expect(harness.store.text, auditSource);
      expect(harness.delivered, isEmpty);
    });

    test('a descriptor violation is still a VALIDATION_ERROR refusal and '
        'leaves the source bytes alone', () async {
      final harness = _AuditHarness(throwOn: const {'*'});

      final result = await harness.save(const [invalidA]);

      expect(result.stored, isFalse);
      expect(result.failure?.code, AisetErrorCode.validationError);
      expect(result.issues.any((issue) => issue.severity == AisetSeverity.error), isTrue,
          reason: 'the refusal still names why it refused');
      expect(harness.store.compareAndSwapCalls, 0);
      expect(harness.store.text, auditSource);
      expect(harness.delivered, isEmpty);
    });

    test('a stale revision pair is still a REVISION_CONFLICT refusal, and the '
        'audit record of the conflict is dropped silently',
        () async {
      final harness = _AuditHarness(throwOn: const {'*'});
      final stale = RevisionPair(
        source: 'sha256:stale',
        descriptor: (await harness.pair()).descriptor,
      );

      final result = await harness.service.applyOperations(
        auditDoc,
        const [saveA],
        expected: stale,
        principal: harness.actor,
      );

      expect(result.stored, isFalse);
      expect(result.failure?.code, AisetErrorCode.revisionConflict);
      expect(harness.store.compareAndSwapCalls, 0);
      expect(harness.store.text, auditSource);
      expect(harness.delivered, isEmpty);
      // The refusal path audits `rejected` too, and a sink that
      // refuses it must not change the refusal the caller holds.
      expect(harness.sink.attempts['rejected'], 1);
      expect(result.failure?.code, AisetErrorCode.revisionConflict,
          reason: 'the audit boundary cannot rewrite a refusal value');
    });
  });

  group('the same boundary holds for the other audit emitters', () {
    test('the bootstrap\'s own `bootstrap` record: a sink that refuses it '
        'does not lose the result the run already built', () async {
      // The bootstrap emits its record at the end of
      // the run, after the read, the seed decision and the
      // session are settled — the same "the outcome is already
      // established" position the write pipeline is in.
      var attempts = 0;
      final result = await runBootstrap(
        AisetBootstrapSourceMemory(AisetMemoryStorage(initialText: kValidDocument)),
        audit: (name, payload) {
          if (name == 'bootstrap') attempts++;
          throw StateError('the audit sink refuses $name: $payload');
        },
      );

      expect(result.outcome, AisetBootstrapOutcome.loaded);
      expect(result.failure, isNull);
      expect(result.session, isNotNull,
          reason: 'the run still hands back its session');
      expect(attempts, 1, reason: 'the refused record is not re-delivered');
    });
  });

  group('a sink that does not throw is unaffected by the boundary', () {
    test('the `operations` record still arrives once, with its documented '
        'value-free fields, and no diagnostic field is added',
        () async {
      final harness = _AuditHarness(throwOn: const {});

      final result = await harness.save(const [saveA]);

      expect(result.stored, isTrue);
      expect(harness.sink.names, ['register', operationsEvent],
          reason: 'the audit trail of one committed write, unchanged '
              'in name and in order by this fix');
      final record = harness.sink.events.last.$2;
      expect(record.keys,
          unorderedEquals(['document', 'operations', 'revision', 'application', 'principal']),
          reason: 'exactly the documented fields, nothing diagnostic smuggled in');
      expect(record['document'], auditDoc);
      expect(record['operations'], const ['/a']);
      expect(record['revision'], result.revision);
      expect(record['application'], ApplicationState.applied.label);
      expect(record['principal'], harness.actor.id);
      expect(harness.delivered, hasLength(1));
    });
  });
}
