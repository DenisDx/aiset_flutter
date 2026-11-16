import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_storage_host/aiset_storage_host.dart';
import 'package:test/test.dart';

import 'test_utils/fake_host.dart';

/// The `host_api` bridge of `SPEC.md` amendment 10: one port call is
/// one host call, and the host's answer becomes the port's answer
/// without the bridge relabeling, upgrading, inventing or
/// emulating anything.
///
/// What each test here pins is a sentence of the documented contract in
/// `lib/src/host_bridge_storage.dart` and `lib/src/host_storage.dart`,
/// checked against the scripted fake. The three load-bearing
/// separations (amendment 11, acceptance STO-05):
///
/// * **absent ≠ invalid ≠ unavailable ≠ forbidden.** All four are
///   port-visible (`NOT_FOUND` / `STORAGE_ERROR`-with-the-invalid
///   -marker / `STORAGE_ERROR` / `FORBIDDEN`) and none is ever
///   the others. The difference decides whether a seed is allowed,
///   so conflating two of them is the data-loss class this whole
///   slice exists to close.
/// * **A throw is not a verdict of success.** An exception
///   around the read is a storage error, never an absent
///   document; an exception around a write is `uncertain`, never a
///   committed write and never a repeated one (amendment 8).
/// * **A revision is a token.** The host's string travels
///   byte-identical in both directions and the bridge never computes,
///   hashes or substitutes one of its own.
///
/// The create discipline — the bridge never emulates a create the
/// host did not confirm — is in `host_create_test.dart`.
void main() {
  /// Bridges a host scripted by [script] and hands back both.
  ({AisetHostBridgeStorage bridge, FakeHost host}) bridged(FakeHostScript script) {
    final host = FakeHost(script);
    return (bridge: AisetHostBridgeStorage(host), host: host);
  }

  /// The host calls of [kind] the bridge made, with their arguments.
  List<(FakeHostCall, Map<String, Object?>)> logOf(
    FakeHost host,
    FakeHostCall kind,
  ) =>
      host.calls.where((entry) => entry.$1 == kind).toList();

  /// A token that is a real-world host token shape (an HTTP
  /// `ETag`), not anything the library would compute.
  const opaqueToken = 'W/"7f3a-x9_ünïcode ⚡\n≠"';

  /// A token that collides with nothing but is also not a
  /// `sha256:` digest.
  const rowVersionToken = 'row-4711';

  group('read: the five host answers stay five port answers', () {
    test('present → the stored document, with the host token and the '
        'host metadata untouched', () async {
      final ctx = bridged(FakeHostScript(
        readResult: const AisetHostReadPresent(
          text: '{ a: 1 } // kept',
          revision: opaqueToken,
          metadata: {'label': 'Vault entry 3'},
        ),
      ));
      final stored = await ctx.bridge.read();
      expect(stored.sourceText, '{ a: 1 } // kept',
          reason: 'the host stores the text; the library parses it — the '
              'bridge does not decode, normalize or trim it');
      expect(stored.revision, opaqueToken);
      expect(stored.loadedFrom, 'host',
          reason: 'the port labels where the bytes came from');
      expect(stored.metadata, {'label': 'Vault entry 3'},
          reason: 'permitted host metadata is surfaced, and a secret '
              'physical path is never added by the bridge '
              '(SPEC.md amendment 10)');
      expect(logOf(ctx.host, FakeHostCall.read), hasLength(1),
          reason: 'one port read is exactly one host read; nothing is '
              'cached as authoritative (amendment 10)');
    });

    test('every port read goes to the host again', () async {
      final ctx = bridged(FakeHostScript());
      await ctx.bridge.read();
      await ctx.bridge.read();
      expect(logOf(ctx.host, FakeHostCall.read), hasLength(2),
          reason: 'the host place is the one authoritative source; the '
              'bridge keeps no copy it might answer from instead');
    });

    test('absent → NOT_FOUND, and nothing else', () async {
      final ctx = bridged(FakeHostScript(readResult: const AisetHostReadAbsent()));
      await expectLater(
        ctx.bridge.read(),
        throwsA(isA<AisetFailure>()
            .having((f) => f.code, 'code', AisetErrorCode.notFound)
            .having((f) => f.code, 'not-storage-error', isNot(AisetErrorCode.storageError))),
      );
    });

    test('invalid → STORAGE_ERROR with the host reason, and NEVER the '
        'NOT_FOUND an absent document answers', () async {
      final ctx = bridged(FakeHostScript(
        readResult: const AisetHostReadInvalid(reason: 'envelope checksum mismatch'),
      ));
      await expectLater(
        ctx.bridge.read(),
        throwsA(isA<AisetFailure>()
            .having((f) => f.code, 'code', AisetErrorCode.storageError)
            .having((f) => f.code, 'not-not-found', isNot(AisetErrorCode.notFound))
            .having((f) => f.detail, 'reason', contains('envelope checksum mismatch'))),
      );
    });

    test('invalid carries the invalid-on-source marker so the LKG '
        'policy of amendment 11 can fire', () async {
      // The host NAMED this answer: a document IS stored and the
      // host cannot interpret it. The port has one code for
      // "no document came back" (`STORAGE_ERROR`), so the distinction
      // travels in the `detail` — and `result.dart` states that
      // the host bridge is the adapter that puts the marker there. Without
      // it a corrupt host document classifies as
      // UNAVAILABLE, the one class with no LKG path at all.
      final ctx = bridged(FakeHostScript(
        readResult: const AisetHostReadInvalid(reason: 'undecodable bytes'),
      ));
      await expectLater(
        ctx.bridge.read(),
        throwsA(isA<AisetFailure>().having(
            (f) => f.detail, 'invalid marker', contains(kAisetBootstrapInvalidOnSourceMarker))),
      );
    });

    test('forbidden → FORBIDDEN, and never absence', () async {
      final ctx = bridged(FakeHostScript(
        readResult: const AisetHostReadForbidden(reason: 'vault lock engaged'),
      ));
      await expectLater(
        ctx.bridge.read(),
        throwsA(isA<AisetFailure>()
            .having((f) => f.code, 'code', AisetErrorCode.forbidden)
            .having((f) => f.code, 'not-not-found', isNot(AisetErrorCode.notFound))
            .having((f) => f.detail, 'reason', contains('vault lock engaged'))),
      );
    });

    test('failure → STORAGE_ERROR, and never NOT_FOUND: an unavailable store '
        'is not an absent document (STO-05)', () async {
      final ctx = bridged(FakeHostScript(
        readResult: const AisetHostReadFailure(reason: 'backend timeout'),
      ));
      await expectLater(
        ctx.bridge.read(),
        throwsA(isA<AisetFailure>()
            .having((f) => f.code, 'code', AisetErrorCode.storageError)
            .having((f) => f.code, 'not-not-found', isNot(AisetErrorCode.notFound))
            .having((f) => f.detail, 'reason', contains('backend timeout'))),
      );
    });

    test('the failure answer carries no invalid marker: unavailable is not '
        'corruption', () async {
      // The other half of the marker contract. A host that
      // cannot reach its backend must not be routed into the LKG
      // fallback policy, because amendment 11 gives that
      // policy only to a document that is present and broken.
      final ctx = bridged(FakeHostScript(
        readResult: const AisetHostReadFailure(reason: 'backend timeout'),
      ));
      await expectLater(
        ctx.bridge.read(),
        throwsA(isA<AisetFailure>().having(
            (f) => f.detail, 'no invalid marker', isNot(contains(kAisetBootstrapInvalidOnSourceMarker)))),
      );
    });

    test('the four non-present answers classify to four different bootstrap '
        'read outcomes', () async {
      // The conflation proof at the boundary that matters: the
      // bridge exists to feed the bootstrap's decision table
      // (`AisetStorageOutcome.ofFailure`), and amendment 11 needs
      // absent / invalid / forbidden / unavailable to stay four
      // different classes on the way. A bridge that phrased two of
      // them the same way would let a seed land on a live
      // document.
      final seen = <String, AisetStorageOutcome>{};
      for (final (name, result) in const <(String, AisetHostReadResult)>[
        ('absent', AisetHostReadAbsent()),
        ('invalid', AisetHostReadInvalid(reason: 'r')),
        ('forbidden', AisetHostReadForbidden(reason: 'r')),
        ('failure', AisetHostReadFailure(reason: 'r')),
      ]) {
        final bridge = AisetHostBridgeStorage(FakeHost(FakeHostScript(readResult: result)));
        seen[name] = AisetStorageOutcome.ofFailure(await _failureOf(bridge.read));
      }
      expect(seen['absent'], AisetStorageOutcome.absent);
      expect(seen['invalid'], AisetStorageOutcome.invalid);
      expect(seen['forbidden'], AisetStorageOutcome.forbidden);
      expect(seen['failure'], AisetStorageOutcome.unavailable);
      expect(seen.values.toSet(), hasLength(4), reason: '$seen');
    });

    test('a present document with an empty token is refused, and the bridge '
        'never computes the missing revision', () async {
      // The token is the CAS precondition. A present answer without one
      // cannot be written conditionally by anyone; hashing the text here
      // would hand the pipeline a token the host has never heard
      // of, and the write would then fail (or worse, conflict)
      // as though the host lied.
      final ctx = bridged(FakeHostScript(
        readResult: const AisetHostReadPresent(text: '{ a: 1 }', revision: ''),
      ));
      final failure = await _failureOf(ctx.bridge.read);
      expect(failure.code, AisetErrorCode.storageError);
      expect(failure.message, contains('never invents'));
      final digest = sourceRevisionOfText('{ a: 1 }');
      expect('${failure.detail}', isNot(contains(digest)),
          reason: 'no local digest is smuggled into the answer');
      expect(logOf(ctx.host, FakeHostCall.compareAndSwap), isEmpty);
    });
  });

  group('read: a host method that throws maps like its matching variant',
      () {
    test('an unstructured host exception is STORAGE_ERROR, never absence and '
        'never a returned document', () async {
      final ctx = bridged(FakeHostScript(throwOnRead: StateError('host crashed')));
      await expectLater(
        ctx.bridge.read(),
        throwsA(isA<AisetFailure>()
            .having((f) => f.code, 'code', AisetErrorCode.storageError)
            .having((f) => f.code, 'not-not-found', isNot(AisetErrorCode.notFound))),
        reason: 'a failed read is never an absent document (STO-05): '
            'this exact conflation is what seeds over a live file',
      );
    });

    test('a host-thrown structured FORBIDDEN keeps its code: throwing is a '
        'fallback route to the same five answers, not a sixth class', () async {
      final ctx = bridged(FakeHostScript(
        throwOnRead: AisetFailure(AisetErrorCode.forbidden, 'denied by policy'),
      ));
      await expectLater(
        ctx.bridge.read(),
        throwsA(isA<AisetFailure>()
            .having((f) => f.code, 'code', AisetErrorCode.forbidden)
            .having((f) => f.message, 'message', 'denied by policy')),
      );
    });

    test('a host-thrown NOT_FOUND keeps its code (the honest absence answer '
        'the host may also raise)', () async {
      final ctx = bridged(FakeHostScript(
        throwOnRead: AisetFailure(AisetErrorCode.notFound, 'nothing stored'),
      ));
      await expectLater(
        ctx.bridge.read(),
        throwsA(isA<AisetFailure>().having((f) => f.code, 'code', AisetErrorCode.notFound)),
      );
    });

    test('a host-thrown write code on the READ path is a contract violation '
        'surfaced as STORAGE_ERROR, never passed through', () async {
      // `REVISION_CONFLICT` has no meaning for a read, and a pipeline
      // that saw it here would treat a broken host as an ordinary
      // conflict. The bridge relabels the violation and names
      // the offending code.
      final ctx = bridged(FakeHostScript(
        throwOnRead: AisetFailure(AisetErrorCode.revisionConflict, 'nonsense from a read'),
      ));
      await expectLater(
        ctx.bridge.read(),
        throwsA(isA<AisetFailure>()
            .having((f) => f.code, 'code', AisetErrorCode.storageError)
            .having((f) => f.message, 'names-the-violation', contains('REVISION_CONFLICT'))),
      );
    });

    test('a read that throws never reaches the host write methods', () async {
      final ctx = bridged(FakeHostScript(throwOnRead: StateError('host crashed')));
      await expectLater(ctx.bridge.read(), throwsA(isA<AisetFailure>()));
      expect(logOf(ctx.host, FakeHostCall.compareAndSwap), isEmpty);
      expect(logOf(ctx.host, FakeHostCall.createIfAbsent), isEmpty,
          reason: 'a failed read licenses no write at all');
    });
  });

  group('compareAndSwap: the four host answers pass through verbatim', () {
    test('committed with a token → committed with the host token '
        'byte-identical, and no invented CommitReport', () async {
      final ctx = bridged(FakeHostScript(
        commitOutcome: const AisetHostCommitCommitted(revision: opaqueToken),
      ));
      final result = await ctx.bridge.compareAndSwap(
          expectedRevision: rowVersionToken, sourceText: '{ a: 2 }');
      expect(result.status, AisetCommitStatus.committed);
      expect(result.isCommitted, isTrue);
      expect(result.revision, opaqueToken);
      expect(result.report, isNull,
          reason: 'the CommitReport is the pipeline\'s own record; the '
              'bridge must not fabricate one');
      expect(result.detail, isEmpty);
    });

    test('committed without a token → committed with no revision: the '
        'bridge claims nothing and re-reads nothing', () async {
      final ctx = bridged(FakeHostScript(commitOutcome: const AisetHostCommitCommitted()));
      final result = await ctx.bridge.compareAndSwap(
          expectedRevision: rowVersionToken, sourceText: '{ a: 2 }');
      expect(result.status, AisetCommitStatus.committed);
      expect(result.revision, isNull);
      expect(logOf(ctx.host, FakeHostCall.read), isEmpty,
          reason: 'the next read establishes the state; the bridge does not '
              'guess a revision behind the host\'s back');
    });

    test('revision conflict → revisionConflict, never relabeled as rejected '
        'or alreadyExists', () async {
      final ctx = bridged(FakeHostScript(
        commitOutcome: const AisetHostCommitConflict(currentRevision: opaqueToken),
      ));
      final result = await ctx.bridge.compareAndSwap(
          expectedRevision: 'stale-token', sourceText: '{ a: 2 }');
      expect(result.status, AisetCommitStatus.revisionConflict);
      expect(result.status, isNot(AisetCommitStatus.rejected));
      expect(result.status, isNot(AisetCommitStatus.alreadyExists));
      expect(result.revision, opaqueToken,
          reason: 'the disclosed current token lets the caller rebase without '
              'another read');
      expect(result.detail, contains(opaqueToken));
    });

    test('conflict with the token withheld → revisionConflict with a '
        'detail that says so', () async {
      final ctx = bridged(FakeHostScript(commitOutcome: const AisetHostCommitConflict()));
      final result = await ctx.bridge.compareAndSwap(
          expectedRevision: 'stale-token', sourceText: '{ a: 2 }');
      expect(result.status, AisetCommitStatus.revisionConflict);
      expect(result.revision, isNull);
      expect(result.detail, contains('without disclosing the current revision'));
    });

    test('rejected → rejected with the host reason verbatim', () async {
      final ctx = bridged(FakeHostScript(
        commitOutcome: const AisetHostCommitRejected(reason: 'read-only place'),
      ));
      final result = await ctx.bridge.compareAndSwap(
          expectedRevision: rowVersionToken, sourceText: '{ a: 2 }');
      expect(result.status, AisetCommitStatus.rejected);
      expect(result.status, isNot(AisetCommitStatus.uncertain));
      expect(result.detail, 'read-only place',
          reason: 'the refusal is the host\'s own words, neither rewritten nor '
              'promoted to a conflict');
      expect(result.isCommitted, isFalse);
    });

    test('uncertain → uncertain with the re-read instruction, never '
        'committed and never a retry', () async {
      final ctx = bridged(FakeHostScript(
        commitOutcome: const AisetHostCommitUncertain(reason: 'ack lost'),
      ));
      final result = await ctx.bridge.compareAndSwap(
          expectedRevision: rowVersionToken, sourceText: '{ a: 2 }');
      expect(result.status, AisetCommitStatus.uncertain);
      expect(result.isCommitted, isFalse,
          reason: 'the amendment-8 trap: an indeterminate outcome reported '
              'as a success');
      expect(result.revision, isNull);
      expect(result.detail, contains('ack lost'));
      expect(result.detail, anyOf(contains('re-read'), contains('never repeat')));
      expect(logOf(ctx.host, FakeHostCall.compareAndSwap), hasLength(1),
          reason: 'exactly one host call: a timeout is uncertain, never a '
              'second write (amendment 8)');
      expect(logOf(ctx.host, FakeHostCall.read), isEmpty,
          reason: 're-reading is the caller\'s move, not the bridge '
              'quietly checking behind it');
    });

    test('the host is called once, with the expected revision and the '
        'source text untouched', () async {
      const text = '{ // comment kept\n  a: "ünïcode ⚡\nnewline" }';
      final ctx = bridged(FakeHostScript());
      await ctx.bridge.compareAndSwap(expectedRevision: opaqueToken, sourceText: text);
      final calls = logOf(ctx.host, FakeHostCall.compareAndSwap);
      expect(calls, hasLength(1));
      expect(calls.single.$2['expectedRevision'], opaqueToken,
          reason: 'the host token went back to the host byte-identical');
      expect(calls.single.$2['sourceText'], text,
          reason: 'the source text is stored verbatim: no reformatting, no '
              're-encoding, no trivia loss (amendment 10)');
    });
  });

  group('compareAndSwap: a throwing host is uncertain, never a verdict', () {
    test('an exception after the write was called → uncertain, not '
        'committed and not a repeat', () async {
      final ctx = bridged(FakeHostScript(throwOnCommit: StateError('connection died')));
      final result = await ctx.bridge.compareAndSwap(
          expectedRevision: rowVersionToken, sourceText: '{ a: 2 }');
      expect(result.status, AisetCommitStatus.uncertain,
          reason: 'a lost write and a lost ACK are indistinguishable from here '
              '(amendment 8)');
      expect(result.isCommitted, isFalse, reason: 'NEVER a silent success');
      expect(logOf(ctx.host, FakeHostCall.compareAndSwap), hasLength(1),
          reason: 'the bridge does not retry, because retrying is the '
              'blind repeat amendment 8 forbids');
    });

    test('a host that throws UNSUPPORTED_CAPABILITY from the write still '
        'answers uncertain and never a success', () async {
      // A host with no conditional write should refuse with
      // `AisetHostCommitRejected`, but the interface documents the
      // throw as an allowed route. Either way the port answer must
      // not be a lie about the bytes, and must not be absence.
      final ctx = bridged(FakeHostScript(
        throwOnCommit: AisetFailure(AisetErrorCode.unsupportedCapability, 'no CAS here'),
      ));
      final result = await ctx.bridge.compareAndSwap(
          expectedRevision: rowVersionToken, sourceText: '{ a: 2 }');
      expect(result.status, AisetCommitStatus.uncertain);
      expect(result.status, isNot(AisetCommitStatus.committed));
    });

    test('a write exception never reaches the read path as a '
        'failure and never turns into a create', () async {
      final ctx = bridged(FakeHostScript(throwOnCommit: StateError('connection died')));
      await ctx.bridge.compareAndSwap(
          expectedRevision: rowVersionToken, sourceText: '{ a: 2 }');
      expect(logOf(ctx.host, FakeHostCall.read), isEmpty);
      expect(logOf(ctx.host, FakeHostCall.createIfAbsent), isEmpty,
          reason: 'an uncertain write is never "repaired" with a create');
    });
  });

  group('compareAndSwap: the port precondition is enforced locally', () {
    test('a blank expected revision is refused without calling the '
        'host', () async {
      final ctx = bridged(FakeHostScript());
      final result =
          await ctx.bridge.compareAndSwap(expectedRevision: '', sourceText: '{ a: 2 }');
      expect(result.status, AisetCommitStatus.rejected);
      expect(result.detail, contains('requires the expected revision'));
      expect(logOf(ctx.host, FakeHostCall.compareAndSwap), isEmpty,
          reason: 'a write with no precondition is an unconditional write, '
              'and amendment 10 forbids it; the host is never '
              'asked to perform one');
    });

    test('a whitespace-only expected revision is refused without calling the '
        'host', () async {
      final ctx = bridged(FakeHostScript());
      final result = await ctx.bridge
          .compareAndSwap(expectedRevision: '   \n\t ', sourceText: '{ a: 2 }');
      expect(result.status, AisetCommitStatus.rejected);
      expect(logOf(ctx.host, FakeHostCall.compareAndSwap), isEmpty);
    });
  });

  group('revisions are opaque tokens the bridge never computes', () {
    test('a host token that is not a digest passes through '
        'byte-identical on every path it travels', () async {
      // The documented round trip: host token → port revision →
      // `expectedRevision` → host. Any step that hashed, truncated,
      // normalized case, or re-encoded would break
      // equality here.
      final ctx = bridged(FakeHostScript(
        readResult: const AisetHostReadPresent(text: '{ a: 1 }', revision: opaqueToken),
        commitOutcome: const AisetHostCommitCommitted(revision: opaqueToken),
      ));
      final stored = await ctx.bridge.read();
      expect(stored.revision, opaqueToken);
      expect(stored.revision.runes.toList(), opaqueToken.runes.toList(),
          reason: 'identical code-unit by code-unit, including the newline and '
              'the astral character');
      await ctx.bridge.compareAndSwap(
          expectedRevision: stored.revision, sourceText: '{ a: 2 }');
      expect(logOf(ctx.host, FakeHostCall.compareAndSwap).single.$2['expectedRevision'],
          opaqueToken);
      final committed = await ctx.bridge.compareAndSwap(
          expectedRevision: stored.revision, sourceText: '{ a: 3 }');
      expect(committed.revision, opaqueToken);
    });

    test('a numeric row version is a valid token: the bridge does not '
        'require the `sha256:` shape', () async {
      final ctx = bridged(FakeHostScript(
        readResult: const AisetHostReadPresent(text: '{ a: 1 }', revision: rowVersionToken),
      ));
      final stored = await ctx.bridge.read();
      expect(stored.revision, rowVersionToken);
      expect(stored.revision, isNot(sourceRevisionOfText(stored.sourceText)),
          reason: 'the token is the host\'s, not a digest of the text the '
              'bridge could have computed');
    });

    test('the host token is not replaced by the text hash even when '
        'the text hash is available', () async {
      const text = '{ a: 1 }';
      final ctx = bridged(FakeHostScript(
        readResult: const AisetHostReadPresent(text: text, revision: 'host-token'),
      ));
      final stored = await ctx.bridge.read();
      expect(stored.revision, 'host-token');
      expect(stored.revision, isNot(sourceRevisionOfText(text)));
    });

    test('the create answer\'s token passes through byte-identical too',
        () async {
      final ctx = bridged(FakeHostScript(
        createOutcome: const AisetHostCreateCommitted(revision: opaqueToken),
      ));
      final result = await ctx.bridge.createIfAbsent('{ a: 1 }');
      expect(result.revision, opaqueToken);
    });
  });

  group('capabilities are read THROUGH the host, never upgraded', () {
    test('a host declaring no conditional write stays a no-CAS adapter', () {
      final ctx = bridged(FakeHostScript(conditionalWrite: false));
      expect(ctx.bridge.capabilities.conditionalWrite, isFalse,
          reason: 'amendment 10: `read` plus an unconditional write is not a '
              'safe concurrent write, so a host that says no must be heard');
      expect(ctx.bridge.capabilities, isNot(same(ctx.host.capabilities)),
          reason: 'the bridge returns its own object with its own mode, '
              'not the host\'s instance');
    });

    test('a host declaring no cross-context concurrency stays limited', () {
      final ctx = bridged(FakeHostScript(crossContextConcurrency: false));
      final caps = ctx.bridge.capabilities;
      expect(caps.conditionalWrite, isTrue, reason: 'a yes is copied too');
      expect(caps.crossContextConcurrency, isFalse);
    });

    test('the mode is the bridge\'s own, and every other field is the '
        'host\'s verbatim — including a host that declares nothing', () {
      // The full verbatim table, on a host that also sets the
      // fields `FakeHost` pins in its own body
      // (`sourcePreservation`, `backup`, `history`,
      // `changeNotifications`, `validationAuthority`) and claims
      // `remote_api` for its mode.
      final declared = const AisetStorageCapabilities(
        mode: StorageMode.remoteApi,
        persistent: false,
        conditionalWrite: false,
        crossContextConcurrency: false,
        sourcePreservation: false,
        backup: true,
        history: true,
        loadLkg: true,
        changeNotifications: true,
        validationAuthority: ValidationAuthority.structural,
        note: 'opaque host place',
      );
      final host = HostWithDeclaredCapabilities(declaredCapabilities: declared);
      final caps = AisetHostBridgeStorage(host).capabilities;

      expect(caps.mode, StorageMode.hostApi,
          reason: 'amendment 10 fixes the mode; the bridge owns this one field '
              'and nothing else');
      expect(caps.persistent, isFalse);
      expect(caps.conditionalWrite, isFalse);
      expect(caps.crossContextConcurrency, isFalse);
      expect(caps.sourcePreservation, isFalse,
          reason: 'a host that reformats its own text says so, and the bridge '
              'does not promise preservation it cannot back');
      expect(caps.backup, isTrue);
      expect(caps.history, isTrue);
      expect(caps.loadLkg, isTrue,
          reason: 'the LKG promise is the host\'s to make; the bootstrap '
              'consults its seam only when this flag is true');
      expect(caps.changeNotifications, isTrue);
      expect(caps.validationAuthority, ValidationAuthority.structural);
      expect(caps.note, 'opaque host place');
      expect(host.calls.where((call) => call == FakeHostCall.capabilities), isNotEmpty,
          reason: 'the flags come from the host object; the bridge defaults '
              'nothing');
    });

    test('a host with an empty note gets a note that adds and '
        'removes no promise', () {
      final host = HostWithDeclaredCapabilities(
        declaredCapabilities: const AisetStorageCapabilities(
          mode: StorageMode.memory,
          persistent: true,
          conditionalWrite: true,
          crossContextConcurrency: true,
          sourcePreservation: true,
          backup: false,
          history: false,
          loadLkg: false,
          changeNotifications: false,
        ),
      );
      final bridge = AisetHostBridgeStorage(host);
      expect(bridge.capabilities.note, isNotEmpty,
          reason: 'a limitation shown by the UI always has some text');
      expect(bridge.capabilities.note, contains('host_api'));
      expect(bridge.capabilities.mode, StorageMode.hostApi,
          reason: 'and the injected note changes no flag');
      expect(bridge.capabilities.persistent, isTrue);
      expect(bridge.capabilities.conditionalWrite, isTrue);
      expect(bridge.capabilities.crossContextConcurrency, isTrue);
    });
  });

  group('the bridge object', () {
    test('is a storage port adapter over the host it was given', () {
      final ctx = bridged(FakeHostScript());
      expect(ctx.bridge, isA<AisetStorage>());
      expect(ctx.bridge.host, same(ctx.host),
          reason: 'the host object is the whole world; the bridge holds no '
              'file, no backend and no second adapter (STO-03)');
      expect(ctx.bridge.toString(), contains('FakeHost'));
    });
  });
}

/// The [AisetFailure] one port read answers with.
Future<AisetFailure> _failureOf(Future<AisetStoredDocument> Function() read) async {
  try {
    await read();
  } on AisetFailure catch (failure) {
    return failure;
  }
  throw StateError('the read answered a document instead of failing');
}
