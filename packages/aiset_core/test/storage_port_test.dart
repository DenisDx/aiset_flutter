import 'package:aiset_core/aiset_core.dart';
import 'package:test/test.dart';

/// The [AisetStorage] PORT contract for the initial create
/// (`SPEC.md` amendment 11: "Initial create uses create-if-absent or an
/// equivalent so two launches do not overwrite each other"), pinned on
/// the core's own reference store.
///
/// The concrete adapters pin the same contract against their real
/// backends — `aiset_storage_io` proves it across two PROCESSES under the
/// sidecar lock, `aiset_storage_web` against the platform fakes.
/// What belongs here is the port's own vocabulary and the rules every
/// implementation must honor:
///
/// * create-if-absent is a port member, not an adapter extra;
/// * the "a document is already there" answer is
///   [AisetCommitStatus.alreadyExists] and carries the EXISTING revision,
///   so two racing first launches converge on the winner and
///   neither clobbers the other;
/// * the CAS path is untouched: a stale revision is still
///   refused, and the create is never smuggled through the
///   conditional write (DECISION(port-contract-cas-absent)).
void main() {
  /// A revision token that is a well-formed `sha256:` string and is
  /// nobody's revision.
  final staleToken = 'sha256:${'1' * 64}';

  group('AisetCommitStatus vocabulary', () {
    test('the create outcome is part of the shared enum and is distinct '
        'from a revision conflict', () {
      // `alreadyExists` is the one case the create path adds. It has a
      // wire spelling like every other member, and it is NOT
      // `revisionConflict` — the CAS answer over an absent
      // document, which a create caller must be able to tell apart.
      expect(AisetCommitStatus.alreadyExists.label, 'already_exists');
      expect(AisetCommitStatus.values, contains(AisetCommitStatus.alreadyExists));
      expect(AisetCommitStatus.alreadyExists, isNot(AisetCommitStatus.revisionConflict));
      // The members of the outcome enum, in declaration order.
      expect(AisetCommitStatus.values, [
        AisetCommitStatus.committed,
        AisetCommitStatus.revisionConflict,
        AisetCommitStatus.rejected,
        AisetCommitStatus.uncertain,
        AisetCommitStatus.alreadyExists,
      ]);
    });

    test('AisetCommitResult carries the create outcome and the existing '
        'revision', () {
      final result = AisetCommitResult(
        AisetCommitStatus.alreadyExists,
        revision: staleToken,
      );
      expect(result.isCommitted, isFalse,
          reason: 'an existing document is not a committed create');
      expect(result.revision, staleToken);
      expect(result.toString(), contains('already_exists'),
          reason: 'the wire spelling is what a host logs and reports');
    });
  });

  group('AisetMemoryStorage implements the create-if-absent port member',
      () {
    test('the reference store is an AisetStorage with the member', () {
      // The port member is abstract, so a store that failed to
      // implement it would not compile; reaching through the
      // port type is what pins the signature the adapters
      // must also satisfy.
      final AisetStorage storage = AisetMemoryStorage(absent: true);
      expect(
        storage.createIfAbsent,
        isA<Future<AisetCommitResult> Function(String)>(),
      );
    });

    test('create commits over an absent document and reports the new '
        'revision', () async {
      final storage = AisetMemoryStorage(absent: true);
      final result = await storage.createIfAbsent('{ a: 1 }');
      expect(result.status, AisetCommitStatus.committed);
      expect(result.revision, sourceRevisionOfText('{ a: 1 }'));
      final stored = await storage.read();
      expect(stored.sourceText, '{ a: 1 }', reason: 'the text is stored verbatim');
      expect(stored.revision, result.revision);
    });

    test('a second create answers alreadyExists with the FIRST revision and '
        'does not overwrite', () async {
      final storage = AisetMemoryStorage(absent: true);
      final first = await storage.createIfAbsent('{ a: 1 }');
      final second = await storage.createIfAbsent('{ a: 2 }');
      expect(first.status, AisetCommitStatus.committed);
      expect(second.status, AisetCommitStatus.alreadyExists);
      expect(second.revision, first.revision,
          reason: 'the loser is told the EXISTING revision so both launches '
              'converge on one document');
      expect(storage.text, '{ a: 1 }', reason: 'a create never overwrites');
    });

    test('a document made present any other way answers the same',
        () async {
      final storage = AisetMemoryStorage(initialText: '{ seeded: true }');
      final result = await storage.createIfAbsent('{ a: 1 }');
      expect(result.status, AisetCommitStatus.alreadyExists);
      expect(result.revision, sourceRevisionOfText('{ seeded: true }'));
      expect(storage.text, '{ seeded: true }');
    });

    test('two concurrent creates for one id: exactly one committed, one '
        'alreadyExists', () async {
      // The race two first launches of one document actually
      // produce. In this store the check-then-write has no await inside
      // it, so one isolate cannot interleave it — precisely what
      // `crossContextConcurrency: false` declares, and why this
      // store is a test double rather than a durable backend.
      const candidateA = '{ winner: "A" }';
      const candidateB = '{ winner: "B" }';
      final storage = AisetMemoryStorage(absent: true);
      final results = await Future.wait([
        storage.createIfAbsent(candidateA),
        storage.createIfAbsent(candidateB),
      ]);
      final committed =
          results.where((r) => r.status == AisetCommitStatus.committed).toList();
      final existing =
          results.where((r) => r.status == AisetCommitStatus.alreadyExists).toList();
      expect(committed, hasLength(1), reason: 'exactly one create lands: $results');
      expect(existing, hasLength(1), reason: 'the other converges: $results');

      // Both callers end up holding the SAME token, and the
      // stored text is one complete candidate rather than a mix.
      final stored = await storage.read();
      expect([candidateA, candidateB], contains(stored.sourceText),
          reason: 'the file holds exactly one whole document');
      expect(existing.single.revision, stored.revision);
      expect(committed.single.revision, stored.revision,
          reason: 'the winner and the loser agree on the revision');
      expect(existing.single.revision, sourceRevisionOfText(stored.sourceText));
    });

    test('the loser of the create race can re-read and write '
        'with the token it was handed', () async {
      // The convergence property the port comment promises: an
      // alreadyExists answer is enough to continue, without a
      // second read.
      final storage = AisetMemoryStorage(absent: true);
      final results = await Future.wait([
        storage.createIfAbsent('{ a: 1 }'),
        storage.createIfAbsent('{ a: 2 }'),
      ]);
      final loser =
          results.singleWhere((r) => r.status == AisetCommitStatus.alreadyExists);
      final followUp = await storage.compareAndSwap(
        expectedRevision: loser.revision!,
        sourceText: '{ a: 3 }',
      );
      expect(followUp.status, AisetCommitStatus.committed,
          reason: 'the reported revision is the real current one');
      expect(storage.text, '{ a: 3 }');
    });
  });

  group('the CAS path is unchanged (no regression)', () {
    test('the memory store still creates through CAS on absence', () async {
      // DOCUMENTED test-double behavior, kept on purpose: this store has
      // no real backend, so no durable adapter may share it — the
      // native-file adapter answers revisionConflict over an absent
      // file and its own test pins that. Adding the create member must
      // not quietly rewrite this.
      final storage = AisetMemoryStorage(absent: true);
      final result = await storage.compareAndSwap(
        expectedRevision: staleToken,
        sourceText: '{ created: true }',
      );
      expect(result.status, AisetCommitStatus.committed);
      expect(storage.text, '{ created: true }');
    });

    test('a stale CAS revision is still refused with the current token',
        () async {
      final storage = AisetMemoryStorage(initialText: '{ a: 1 }');
      final result = await storage.compareAndSwap(
        expectedRevision: 'sha256:${'0' * 32}',
        sourceText: '{ a: 2 }',
      );
      expect(result.status, AisetCommitStatus.revisionConflict);
      expect(result.revision, sourceRevisionOfText('{ a: 1 }'));
      expect(storage.text, '{ a: 1 }');
    });

    test('creating first does not turn a later CAS into a create', () async {
      // The two members stay independent: once the create establishes a
      // revision, a CAS with a stale expectation is refused exactly as it
      // always was.
      final storage = AisetMemoryStorage(absent: true);
      final created = await storage.createIfAbsent('{ a: 1 }');
      expect(created.status, AisetCommitStatus.committed);
      final stale = await storage.compareAndSwap(
        expectedRevision: 'sha256:${'f' * 64}',
        sourceText: '{ a: 2 }',
      );
      expect(stale.status, AisetCommitStatus.revisionConflict);
      expect(stale.revision, created.revision);
      expect(storage.text, '{ a: 1 }');
    });

    test('a CAS is never answered alreadyExists and a create is never '
        'answered revisionConflict', () async {
      // The two commands keep two disjoint outcome sets: a
      // caller that treats a converged create as a conflict (or
      // vice versa) gets a failing test here, not a
      // silent behavior change.
      final storage = AisetMemoryStorage(absent: true);
      final created = await storage.createIfAbsent('{ a: 1 }');
      expect(created.status, isNot(AisetCommitStatus.revisionConflict));
      final existing = await storage.createIfAbsent('{ a: 2 }');
      expect(existing.status, isNot(AisetCommitStatus.revisionConflict));
      final conflict = await storage.compareAndSwap(
        expectedRevision: staleToken,
        sourceText: '{ a: 3 }',
      );
      expect(conflict.status, isNot(AisetCommitStatus.alreadyExists));
      expect(conflict.status, AisetCommitStatus.revisionConflict);
    });
  });
}
