import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_storage_host/aiset_storage_host.dart';
import 'package:test/test.dart';

import 'test_utils/fake_host.dart';

/// The create discipline of the `host_api` bridge
/// (`SPEC.md` amendment 11: "Initial create uses create-if-absent or an
/// equivalent so two launches do not overwrite each other"; the
/// A45 lesson of the `aiset_service` profile, applied to host
/// mode).
///
/// The rule the whole file protects: the bridge NEVER emulates a
/// create the host did not confirm. It performs exactly
/// one host create call when it is called, and never any
/// read-then-write, CAS-then-write, or retry of its own
/// — a host without the capability gets the honest refusal
/// surfaced, not a fabricated operation. That emulation is
/// the exact defect a first run against an ambiguous backend
/// produces (STO-05), and the call log is the proof.
void main() {
  /// Bridges a host scripted by [script] and hands back both.
  ({AisetHostBridgeStorage bridge, FakeHost host}) bridged(FakeHostScript script) {
    final host = FakeHost(script);
    return (bridge: AisetHostBridgeStorage(host), host: host);
  }

  /// The host calls of [kind] the bridge made.
  List<Map<String, Object?>> logOf(FakeHost host, FakeHostCall kind) => [
        for (final entry in host.calls)
          if (entry.$1 == kind) entry.$2,
      ];

  const hostToken = 'W/"opaque-host-token"';

  group('host-confirmed create outcomes map to the port\'s vocabulary', () {
    test('committed → committed with the host token, exactly one '
        'host call', () async {
      final ctx = bridged(FakeHostScript(
        createOutcome: const AisetHostCreateCommitted(revision: hostToken),
      ));
      final result = await ctx.bridge.createIfAbsent('{ a: 1 }');
      expect(result.status, AisetCommitStatus.committed);
      expect(result.isCommitted, isTrue);
      expect(result.revision, hostToken,
          reason: 'the host\'s token for the new representation, '
              'verbatim');
      final calls = logOf(ctx.host, FakeHostCall.createIfAbsent);
      expect(calls, hasLength(1));
      expect(calls.single['sourceText'], '{ a: 1 }',
          reason: 'the seed bytes are handed to the host verbatim');
      expect(logOf(ctx.host, FakeHostCall.compareAndSwap), isEmpty,
          reason: 'a create never goes through the conditional write');
      expect(logOf(ctx.host, FakeHostCall.read), isEmpty,
          reason: 'the bridge does not pre-read to "help" a host that '
              'owns the atomic check itself');
    });

    test('alreadyExists with the host\'s current revision → already_exists '
        'with that revision, not a failure', () async {
      final ctx = bridged(FakeHostScript(
        createOutcome: const AisetHostCreateAlreadyExists(currentRevision: hostToken),
      ));
      final result = await ctx.bridge.createIfAbsent('{ a: 1 }');
      expect(result.status, AisetCommitStatus.alreadyExists,
          reason: 'convergence, not failure (amendment 11)');
      expect(result.status, isNot(AisetCommitStatus.revisionConflict),
          reason: 'there is no expectation to conflict with; a '
              'caller that confuses them reads a converged launch as an '
              'error');
      expect(result.status, isNot(AisetCommitStatus.rejected));
      expect(result.revision, hostToken,
          reason: 'the EXISTING token so both racing launches adopt the '
              'winner');
      expect(result.isCommitted, isFalse);
      expect(logOf(ctx.host, FakeHostCall.createIfAbsent), hasLength(1),
          reason: 'the host already had a document; nothing more is '
              'written');
    });

    test('alreadyExists with the revision withheld → already_exists with '
        'a null revision, which the caller answers by '
        're-reading', () async {
      final ctx = bridged(FakeHostScript(
        createOutcome: const AisetHostCreateAlreadyExists(),
      ));
      final result = await ctx.bridge.createIfAbsent('{ a: 1 }');
      expect(result.status, AisetCommitStatus.alreadyExists);
      expect(result.revision, isNull,
          reason: 'the bridge neither claims a token nor reads the document '
              'to invent one');
    });

    test('rejected → rejected with the host reason verbatim', () async {
      final ctx = bridged(FakeHostScript(
        createOutcome: const AisetHostCreateRejected(reason: 'vault is locked'),
      ));
      final result = await ctx.bridge.createIfAbsent('{ a: 1 }');
      expect(result.status, AisetCommitStatus.rejected);
      expect(result.status, isNot(AisetCommitStatus.uncertain));
      expect(result.isCommitted, isFalse);
      expect(result.detail, 'vault is locked');
    });

    test('a host that cannot confirm the absence refuses the '
        'create, and the bridge surfaces the refusal without '
        'creating', () async {
      // The amendment's central sentence for the host: a
      // host NOT SURE of absence refuses here and MUST NOT
      // create. The bridge's job is to not quietly become
      // the certainty the host lacked.
      final ctx = bridged(FakeHostScript(
        createOutcome: const AisetHostCreateRejected(
            reason: 'the host cannot tell whether a document exists'),
      ));
      final result = await ctx.bridge.createIfAbsent('{ a: 1 }');
      expect(result.status, AisetCommitStatus.rejected);
      expect(result.isCommitted, isFalse);
      expect(logOf(ctx.host, FakeHostCall.compareAndSwap), isEmpty,
          reason: 'an unconfirmed state never licenses a write through the '
              'other door');
    });

    test('uncertain → port uncertain with the re-read instruction, and '
        'exactly one create', () async {
      final ctx = bridged(FakeHostScript(
        createOutcome: const AisetHostCreateUncertain(reason: 'timed out mid-write'),
      ));
      final result = await ctx.bridge.createIfAbsent('{ a: 1 }');
      expect(result.status, AisetCommitStatus.uncertain,
          reason: 'the create may have landed (amendment 8); the caller '
              're-reads, and reporting it as `rejected` would '
              'read as "nothing was written" and invite the blind '
              'repeat');
      expect(result.isCommitted, isFalse);
      expect(result.revision, isNull);
      expect(result.detail, anyOf(contains('re-read'), contains('never repeat')));
      expect(logOf(ctx.host, FakeHostCall.createIfAbsent), hasLength(1),
          reason: 'the create is never retried');
    });

    test('unsupported → rejected naming UNSUPPORTED_CAPABILITY, never an '
        'emulated create', () async {
      final ctx = bridged(FakeHostScript(
        createOutcome: const AisetHostCreateUnsupported('no atomic create here'),
      ));
      final result = await ctx.bridge.createIfAbsent('{ a: 1 }');
      expect(result.status, AisetCommitStatus.rejected);
      expect(result.isCommitted, isFalse);
      expect(result.detail, contains(AisetErrorCode.unsupportedCapability),
          reason: 'the stable code names the refusal — that is how the '
              'bootstrap recognizes the honest first-run '
              'block story');
      expect(result.detail, contains('no atomic create here'),
          reason: 'and the host\'s own reason travels with it');
      expect(logOf(ctx.host, FakeHostCall.compareAndSwap), isEmpty);
      expect(logOf(ctx.host, FakeHostCall.read), isEmpty,
          reason: 'the read-then-write emulation of a create is the A45 '
              'defect; the bridge never performs it');
    });

    test('committed without a token → committed with no revision', () async {
      final ctx = bridged(FakeHostScript(
        createOutcome: const AisetHostCreateCommitted(),
      ));
      final result = await ctx.bridge.createIfAbsent('{ a: 1 }');
      expect(result.status, AisetCommitStatus.committed);
      expect(result.revision, isNull,
          reason: 'a host that reports no token is answered with no '
              'token, not a locally computed hash');
    });
  });

  group('the interface\'s honest default: a host that does not '
      'implement createIfAbsent', () {
    test('AisetHostOptionalCreate answers AisetHostCreateUnsupported, and '
        'the bridge turns that into the rejected port answer', () async {
      // This is the production shape: a host without an
      // atomic create composes the mixin in, and this test
      // pins that the mixin refusal reaches the port as
      // the code-named refusal, not an error and not a
      // success.
      final declared = const AisetStorageCapabilities(
        mode: StorageMode.hostApi,
        persistent: true,
        conditionalWrite: true,
        crossContextConcurrency: true,
        sourcePreservation: true,
        backup: false,
        history: false,
        loadLkg: false,
        changeNotifications: false,
        note: 'host without an atomic create',
      );
      final host = HostWithDeclaredCapabilities(declaredCapabilities: declared);
      final bridge = AisetHostBridgeStorage(host);
      final result = await bridge.createIfAbsent('{ a: 1 }');
      expect(result.status, AisetCommitStatus.rejected);
      expect(result.isCommitted, isFalse);
      expect(result.detail, contains(AisetErrorCode.unsupportedCapability));
      expect(host.calls, isNot(contains(FakeHostCall.compareAndSwap)),
          reason: 'the refusal was answered without the bridge '
              'reaching for another write method');
    });
  });

  group('an exception around the host create is uncertain', () {
    test('a host that throws from createIfAbsent → uncertain, never '
        'a silent failure and never a retry', () async {
      final ctx = bridged(FakeHostScript(throwOnCreate: StateError('died mid-create')));
      final result = await ctx.bridge.createIfAbsent('{ a: 1 }');
      expect(result.status, AisetCommitStatus.uncertain,
          reason: 'the create may have landed before the host lost the '
              'connection (amendment 8)');
      expect(result.isCommitted, isFalse, reason: 'NEVER a silent success');
      expect(logOf(ctx.host, FakeHostCall.createIfAbsent), hasLength(1));
      expect(logOf(ctx.host, FakeHostCall.compareAndSwap), isEmpty,
          reason: 'an uncertain create is not "recovered" by a blind '
              'conditional write');
      expect(logOf(ctx.host, FakeHostCall.read), isEmpty,
          reason: 'the re-read is the caller\'s decision, not a side '
              'effect the bridge sneaks in');
    });

    test('a host that throws a structured UNSUPPORTED_CAPABILITY from the '
        'create still answers uncertain, and the bridge does not '
        're-read the document', () async {
      // This is a documented tension, pinned as the
      // code behaves: `createIfAbsent` says a host MAY
      // "throw `UNSUPPORTED_CAPABILITY` itself", and the
      // exception rule says any throw from a write is
      // `uncertain`. The uncertain mapping is the
      // safe side — a create is always a write, so
      // treating a mid-create crash as a clean refusal
      // could allow a blind repeat. A host that means
      // "I cannot create" should answer
      // `AisetHostCreateUnsupported` (the mixin
      // default, tested above), and the bridge
      // forwards the code-named refusal the bootstrap needs for
      // `firstRunBlocked`.
      final ctx = bridged(FakeHostScript(
        throwOnCreate: AisetFailure(AisetErrorCode.unsupportedCapability, 'no create route'),
      ));
      final result = await ctx.bridge.createIfAbsent('{ a: 1 }');
      expect(result.status, AisetCommitStatus.uncertain);
      expect(result.status, isNot(AisetCommitStatus.rejected));
      expect(logOf(ctx.host, FakeHostCall.read), isEmpty);
    });
  });

  group('what the bridge never does', () {
    test('a failed create is never reported as a committed '
        'write under any host answer', () async {
      for (final outcome in <AisetHostCreateOutcome>[
        const AisetHostCreateRejected(reason: 'no'),
        const AisetHostCreateUnsupported('no'),
        const AisetHostCreateUncertain(reason: 'no'),
        const AisetHostCreateAlreadyExists(currentRevision: 'x'),
      ]) {
        final ctx = bridged(FakeHostScript(createOutcome: outcome));
        final result = await ctx.bridge.createIfAbsent('{ a: 1 }');
        expect(result.isCommitted, isFalse, reason: '${outcome.runtimeType}');
        expect(result.status, isNot(AisetCommitStatus.committed),
            reason: '${outcome.runtimeType}');
      }
    });

    test('a successful create is never reported as anything else', () async {
      final ctx = bridged(FakeHostScript(
        createOutcome: const AisetHostCreateCommitted(revision: hostToken),
      ));
      final result = await ctx.bridge.createIfAbsent('{ a: 1 }');
      expect(result.status, AisetCommitStatus.committed);
      expect(result.status, isNot(AisetCommitStatus.alreadyExists),
          reason: 'the winner of a create race must not read as the '
              'loser');
    });

    test('the bridge does not decide absence itself: it calls the '
        'host create exactly when called', () async {
      // The create call itself carries no
      // "confirm absence first" step: the amendment makes
      // the existence check and the write ONE atomic step at
      // the host's level, and the bridge keeps that
      // atomicity by making exactly one host call.
      final ctx = bridged(FakeHostScript());
      await ctx.bridge.createIfAbsent('{ a: 1 }');
      expect(logOf(ctx.host, FakeHostCall.read), isEmpty);
      expect(logOf(ctx.host, FakeHostCall.createIfAbsent), hasLength(1));
    });
  });
}
