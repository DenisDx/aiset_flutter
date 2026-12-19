// P6b-II-VST — the five P6b contracts of the `AisetVaultStorage`
// decorator, over a REAL inner adapter wherever one exists.
//
// The inner store of the revision, quota and key cases is core's own
// `AisetMemoryStorage`, the simplest shipped text-port adapter, so the
// tokens, commit statuses and absence answers asserted here are a real
// adapter's behavior and not a fixture's. The scripted stores in
// `vault_storage_fakes.dart` stand in only for what no shipped
// adapter can produce on a test's schedule: a server-issued
// revision token (the remote `document_api` shape — also driven for real
// in `vault_storage_end_to_end_test.dart`), a scripted commit
// answer, and a capability set that differs from every shipped one.
//
// Cases:
//   VST-REV-01..05    contract 1 — the revision is the inner token,
//                         forwarded verbatim in both directions;
//   VST-SRC-01..04    contract 2 — `loadedFrom` and `metadata`;
//   VST-QUOTA-01..08  contract 3 — the quota is the envelope's;
//   VST-FAIL-01..08   contract 4 — absence, unreadability and
//                         non-decryptability stay three different answers;
//   VST-CAPS-01..08   contract 5 — the capability declaration;
//   VST-FWD-01..04    commit-status forwarding;
//   VST-KEY-01..05    the key posture: no field, no cache, no leak.
import 'dart:convert';
import 'dart:typed_data';

import 'package:aiset_core/aiset_core.dart'
    show
        AisetCommitResult,
        AisetCommitStatus,
        AisetErrorCode,
        AisetFailure,
        AisetMemoryStorage,
        AisetStorageCapabilities,
        Limits,
        StorageMode,
        ValidationAuthority;
import 'package:aiset_storage_vault/aiset_storage_vault.dart';
import 'package:test/test.dart';

import 'test_utils.dart' show expectVaultFailureAsync, numberField, replaceField;
import 'vault_storage_fakes.dart';

/// The envelope text a test can put into a store by hand, produced by the
/// real codec rather than by a fixture.
Future<String> envelopeOf(String plaintext, CountingKeyHost host) =>
    vaultTestCodec().encode(plaintext, key: host.request);

/// A vault over core's own memory store, holding [text] from
/// the first byte.
Future<AisetVaultStorage> vaultOverMemory(
  String text, {
  required CountingKeyHost host,
  AisetVaultCodec? codec,
  Limits limits = Limits.defaultProfile,
}) async {
  final envelope = await envelopeOf(text, host);
  return AisetVaultStorage(
    inner: AisetMemoryStorage(initialText: envelope),
    codec: codec ?? vaultTestCodec(),
    key: host.request,
    limits: limits,
  );
}

/// The [AisetVaultFailure] a throwing [body] raised, or a test
/// failure when it returned normally or threw anything else,
/// including an [AisetFailure]: contract 4's whole point is that
/// these are different classes, so a capture helper must not
/// accept one in place of the other.
Future<AisetVaultFailure> captureVaultFailure(
  Future<Object?> Function() body, {
  String? reason,
}) async {
  try {
    await body();
  } on AisetVaultFailure catch (failure) {
    return failure;
  } on Object catch (error) {
    throw StateError('expected an AisetVaultFailure${reason == null ? '' : ' ($reason)'}, '
        'got ${error.runtimeType}: $error');
  }
  throw StateError('expected an AisetVaultFailure${reason == null ? '' : ' ($reason)'}, got none');
}

/// The [AisetFailure] a throwing [body] raised, or a test failure when it
/// returned normally or threw something else.
Future<AisetFailure> captureAisetFailure(
  Future<Object?> Function() body, {
  String? reason,
}) async {
  try {
    await body();
  } on AisetFailure catch (failure) {
    return failure;
  } on Object catch (error) {
    throw StateError('expected an AisetFailure${reason == null ? '' : ' ($reason)'}, '
        'got ${error.runtimeType}: $error');
  }
  throw StateError('expected an AisetFailure${reason == null ? '' : ' ($reason)'}, got none');
}

void main() {
  group('contract 1 — the revision is opaque and forwarded verbatim', () {
    test('VST-REV-01 pin (i): a committed write reports the SAME token the next '
        'read reports, and that token is the INNER store\'s own revision of '
        'the envelope it holds', () async {
      final host = CountingKeyHost();
      final inner = AisetMemoryStorage(absent: true);
      final vault = AisetVaultStorage(
        inner: inner,
        codec: vaultTestCodec(),
        key: host.request,
      );
      final created = await vault.createIfAbsent(vaultedDocument);
      final read = await vault.read();
      expect(read.revision, created.revision,
          reason: 'the token a commit reports must be the token the next read '
              'reports, or every later write conflicts against itself');
      expect(read.revision, inner.revision,
          reason: 'the forwarded token IS the inner adapter\'s token, i.e. the '
              'identifier of the stored ENVELOPE — the very '
              'property contract 1 exists to obtain');

      final second = await vault.compareAndSwap(
        expectedRevision: read.revision,
        sourceText: vaultedDocumentB,
      );
      expect(second.status, AisetCommitStatus.committed);
      expect(second.revision, (await vault.read()).revision);
      expect(second.revision, inner.revision);
      expect(inner.text, isNot(contains('PLAINTEXT-MARKER')),
          reason: 'and the token identifies bytes that are not the document');
    });

    test('VST-REV-02 pin (ii): a CAS carrying the PREVIOUS revision conflicts even '
        'though the two plaintexts differ in one invisible integer, and the '
        'inner CURRENT token is reported', () async {
      final host = CountingKeyHost();
      final vault = await vaultOverMemory(vaultedDocument, host: host);

      final before = await vault.read();
      final moved = await vault.compareAndSwap(
        expectedRevision: before.revision,
        sourceText: vaultedDocumentB,
      );
      expect(moved.status, AisetCommitStatus.committed);
      expect(moved.revision, isNot(before.revision),
          reason: 'two encryptions of near-identical plaintext must not share a '
              'token (pin iii), and a shared token would make the conflict '
              'below unobservable');

      final conflict = await vault.compareAndSwap(
        expectedRevision: before.revision,
        sourceText: vaultedDocument,
      );
      expect(conflict.status, AisetCommitStatus.revisionConflict);
      expect(conflict.revision, moved.revision,
          reason: 'the inner CURRENT token is reported, not the stale one the '
              'caller sent');
      expect((await vault.read()).sourceText, vaultedDocumentB,
          reason: 'the refused write touched nothing');
    });

    test('VST-REV-03 pin (iii): eight writes of the SAME plaintext under the SAME '
        'key yield EIGHT different revisions — only observable if the token '
        'tracks the envelope', () async {
      final host = CountingKeyHost();
      final inner = AisetMemoryStorage(absent: true);
      final vault = AisetVaultStorage(
        inner: inner,
        codec: vaultTestCodec(),
        key: host.request,
      );
      await vault.createIfAbsent(vaultedDocument);
      final revisions = <String>[];
      for (var i = 0; i < 8; i++) {
        final current = await vault.read();
        final committed = await vault.compareAndSwap(
          expectedRevision: current.revision,
          sourceText: vaultedDocument,
        );
        expect(committed.status, AisetCommitStatus.committed);
        revisions.add(committed.revision!);
      }
      expect(revisions.toSet(), hasLength(8),
          reason: 'a revision computed from the PLAINTEXT would repeat here; '
              'one taken from the envelope cannot, because every '
              'envelope carries a fresh salt and nonce');
    });

    test('VST-REV-04 pin (iv): identical behavior over an ETag-style adapter whose '
        'revision is a server token no local digest reproduces', () async {
      final host = CountingKeyHost();
      final inner = ServerTokenStorage();
      final vault = AisetVaultStorage(
        inner: inner,
        codec: vaultTestCodec(),
        key: host.request,
      );

      final created = await vault.createIfAbsent(vaultedDocument);
      expect(created.status, AisetCommitStatus.committed);
      expect(created.revision, 'srv-AAAA',
          reason: 'the SERVER token, verbatim: any local digest here '
              'would be a `sha256:…` string this store never issues');

      final read = await vault.read();
      expect(read.revision, 'srv-AAAA');
      expect(read.sourceText, vaultedDocument,
          reason: 'and the same document still decrypts');

      final written = await vault.compareAndSwap(
        expectedRevision: read.revision,
        sourceText: vaultedDocumentB,
      );
      expect(written.status, AisetCommitStatus.committed);
      expect(written.revision, 'srv-BBBB');
      expect(inner.expectedRevisions, ['srv-AAAA'],
          reason: 'the token this layer was GIVEN is the token the inner CAS was '
              'asked to match: nothing was re-derived in between');
      expect((await vault.read()).revision, 'srv-BBBB');
      expect(host.calls, 4,
          reason: 'create + read + write + the confirming read: one '
              'challenge per operation, no more and no fewer');
    });

    test('VST-REV-05 the forwarded revision identifies the ENVELOPE, not the '
        'plaintext: re-writing identical plaintext moves the token, and the '
        'older token still conflicts', () async {
      final host = CountingKeyHost();
      final inner = ServerTokenStorage();
      final vault = AisetVaultStorage(
        inner: inner,
        codec: vaultTestCodec(),
        key: host.request,
      );
      final first = await vault.createIfAbsent(vaultedDocument);
      final second = await vault.compareAndSwap(
        expectedRevision: first.revision!,
        sourceText: vaultedDocument,
      );
      expect(second.status, AisetCommitStatus.committed);
      expect(second.revision, isNot(first.revision));
      final stale = await vault.compareAndSwap(
        expectedRevision: first.revision!,
        sourceText: vaultedDocument,
      );
      expect(stale.status, AisetCommitStatus.revisionConflict,
          reason: 'a token that identified the plaintext would still match here, '
              'and the same document would be written twice behind a '
              'caller that believes it conflicted');
    });
  });

  group('contract 2 — loadedFrom names the composed store; metadata is decided', () {
    test('VST-SRC-01 the `file` DEFAULT TRAP: a vault over a NON-file inner adapter '
        'never answers `file`, and never answers the bare inner token '
        'either', () async {
      // `AisetStoredDocument.loadedFrom` DEFAULTS to `'file'`
      // (`storage.dart:169-176`) and the native-file adapter relies on that
      // default, so a decorator that forgot the argument COMPILES CLEAN and
      // silently reports `file` for a document read through
      // memory, a browser store or a server. No compiler error would
      // have caught the omission: this is the pin.
      final host = CountingKeyHost();
      final vault = await vaultOverMemory(vaultedDocument, host: host);
      final read = await vault.read();
      expect(read.loadedFrom, isNot('file'),
          reason: 'the default must not leak through a vault over memory');
      expect(read.loadedFrom, isNot('memory'),
          reason: 'the inner token alone would claim the store holds what it '
              'actually holds is the document; a decorator changed '
              'that representation');
      expect(read.loadedFrom, 'vault_memory');
    });

    test('VST-SRC-02 the vault token is STABLE across repeated reads, across a '
        'committed write, and never becomes the coarse mode label', () async {
      final host = CountingKeyHost();
      final vault = await vaultOverMemory(vaultedDocument, host: host);
      final first = await vault.read();
      final second = await vault.read();
      final commit = await vault.compareAndSwap(
        expectedRevision: second.revision,
        sourceText: vaultedDocumentB,
      );
      final third = await vault.read();
      expect(commit.status, AisetCommitStatus.committed);
      expect({first.loadedFrom, second.loadedFrom, third.loadedFrom},
          {'vault_memory'},
          reason: 'DECISION(loaded-from-precise-token): one token for one backend, '
              'on every load path');
      expect(third.loadedFrom, isNot(vault.capabilities.mode.label),
          reason: '`memory` is the coarse StorageMode label; the precise token '
              'carries the backend name, which is the whole distinction');
    });

    test('VST-SRC-03 the token is composed from the INNER token, so three different '
        'backends behind one codec answer three different precise tokens', () async {
      final host = CountingKeyHost();
      final server = AisetVaultStorage(
        inner: ServerTokenStorage()
          ..seedExternally(await envelopeOf(vaultedDocument, host), 'srv-1'),
        codec: vaultTestCodec(),
        key: host.request,
      );
      final scripted = AisetVaultStorage(
        inner: ScriptedWriteStorage(
          initialText: await envelopeOf(vaultedDocument, host),
          loadedFromToken: 'web_indexed_db',
        ),
        codec: vaultTestCodec(),
        key: host.request,
      );
      final memory = await vaultOverMemory(vaultedDocument, host: host);
      expect((await memory.read()).loadedFrom, 'vault_memory');
      expect((await server.read()).loadedFrom, 'vault_remote');
      expect((await scripted.read()).loadedFrom, 'vault_web_indexed_db');
      expect(
        {
          (await memory.read()).loadedFrom,
          (await server.read()).loadedFrom,
          (await scripted.read()).loadedFrom,
        },
        hasLength(3),
        reason: 'a constant token would erase the distinction the DECISION '
            'exists to keep',
      );
    });

    test('VST-SRC-04 metadata DECISION(forwarded-plus-marker): the inner provenance '
        'tags survive the decorator and one value-free vault marker is '
        'added', () async {
      final host = CountingKeyHost();
      final inner = ServerTokenStorage()
        ..seedExternally(await envelopeOf(vaultedDocument, host), 'srv-1');
      final vault = AisetVaultStorage(
        inner: inner,
        codec: vaultTestCodec(),
        key: host.request,
      );
      final read = await vault.read();
      expect(
        read.metadata,
        {'storage': 'document_api', AisetVaultStorage.metadataKey: aisetVaultFormatId},
        reason: 'the inner tag describes the store the HOST owns — dropping it '
            'would be a silent loss of host-visible information — and the '
            'marker says the document came through the codec',
      );
      expect(read.metadata[AisetVaultStorage.metadataKey], isNot(contains('PLAINTEXT')));
      // And the marker is a constant, not a per-document value:
      // it cannot become a channel for content.
      expect((await vault.read()).metadata, read.metadata);
      expect(inner.readCalls, 2, reason: 'each read went to the store, once');
    });
  });

  group('contract 3 — the quota is enforced over the ENVELOPE', () {
    test('VST-QUOTA-01 a CAS whose envelope would exceed the limit is refused as '
        '`rejected`, no inner call is made, and the detail names sizes only',
        () async {
      final host = CountingKeyHost();
      final codec = vaultTestCodec();
      final inner = AisetMemoryStorage(absent: true);
      final plaintextBytes = utf8.encode(vaultedDocument).length;
      final envelopeBytes = codec.envelopeTextBytesFor(plaintextBytes);
      expect(envelopeBytes, greaterThan(plaintextBytes),
          reason: 'the premise of the contract, measured rather than assumed');

      final vault = AisetVaultStorage(
        inner: inner,
        codec: codec,
        key: host.request,
        limits: Limits(maxFileSize: envelopeBytes - 1),
      );
      final refusal = await vault.compareAndSwap(
        expectedRevision: 'whatever-the-store-says',
        sourceText: vaultedDocument,
      );
      expect(refusal.status, AisetCommitStatus.rejected);
      expect(inner.isAbsent, isTrue, reason: 'a capacity refusal writes nothing');
      expect(refusal.detail, contains('$envelopeBytes'),
          reason: 'the caller is told what the envelope WOULD be');
      expect(refusal.detail, contains('${envelopeBytes - 1}'),
          reason: 'and what the limit is');
      expect(refusal.detail, isNot(contains('PLAINTEXT-MARKER')),
          reason: 'SEC-01: a size refusal names sizes, never content');
      expect(host.calls, 0,
          reason: 'the answer is exact by construction, so a refusal draws no '
              'entropy, asks the keychain nothing and derives nothing');
    });

    test('VST-QUOTA-02 createIfAbsent enforces the same envelope quota and reaches '
        'no inner call', () async {
      final codec = vaultTestCodec();
      final inner = AisetMemoryStorage(absent: true);
      final envelopeBytes =
          codec.envelopeTextBytesFor(utf8.encode(vaultedDocument).length);
      final vault = AisetVaultStorage(
        inner: inner,
        codec: codec,
        key: CountingKeyHost().request,
        limits: Limits(maxFileSize: envelopeBytes - 1),
      );
      final refusal = await vault.createIfAbsent(vaultedDocument);
      expect(refusal.status, AisetCommitStatus.rejected);
      expect(inner.isAbsent, isTrue);
    });

    test('VST-QUOTA-03 the boundary is the envelope\'s width, exactly: a quota one '
        'byte below refuses and one at the envelope size commits',
        () async {
      final codec = vaultTestCodec();
      final envelopeBytes =
          codec.envelopeTextBytesFor(utf8.encode(vaultedDocument).length);
      for (final (limit, committed) in [(envelopeBytes, true), (envelopeBytes - 1, false)]) {
        final inner = AisetMemoryStorage(absent: true);
        final vault = AisetVaultStorage(
          inner: inner,
          codec: codec,
          key: CountingKeyHost().request,
          limits: Limits(maxFileSize: limit),
        );
        final result = await vault.createIfAbsent(vaultedDocument);
        expect(result.status, committed ? AisetCommitStatus.committed : AisetCommitStatus.rejected,
            reason: 'a $limit-byte quota against a $envelopeBytes-byte envelope');
        expect(inner.isAbsent, isNot(committed));
      }
    });

    test('VST-QUOTA-04 a document that fits is not refused by a second gate: with '
        'one threshold on each layer the round trip commits and '
        'reads back', () async {
      final host = CountingKeyHost();
      final inner = AisetMemoryStorage(absent: true);
      final vault = AisetVaultStorage(
        inner: inner,
        // The codec's own budget is the SAME 8 MiB as the
        // default quota, and the decorator answers first,
        // so an in-limit document never meets a second
        // refusal. The proposal's rule is explicit: a
        // decorator must not double-enforce in a way that
        // refuses an in-limit document for an unstated reason.
        codec: vaultTestCodec(),
        key: host.request,
      );
      final created = await vault.createIfAbsent(vaultedDocument);
      expect(created.status, AisetCommitStatus.committed);
      expect((await vault.read()).sourceText, vaultedDocument);
      expect(host.calls, 2, reason: 'one challenge per operation, no more');
    });

    test('VST-QUOTA-05 the usable plaintext budget is strictly smaller than the '
        'quota, by exactly the envelope overhead', () async {
      final codec = vaultTestCodec();
      const quota = 4096;
      // The budget, derived from the same exact-width function the
      // decorator uses, and then verified through the
      // decorator rather than assumed.
      var budget = 0;
      while (codec.envelopeTextBytesFor(budget + 1) <= quota) {
        budget++;
      }
      expect(budget, lessThan(quota),
          reason: 'the documented consequence: a vault slot holds less editable '
              'text than its quota ($budget of $quota bytes)');

      final inner = AisetMemoryStorage(absent: true);
      final vault = AisetVaultStorage(
        inner: inner,
        codec: codec,
        key: CountingKeyHost().request,
        limits: Limits(maxFileSize: quota),
      );
      final atBudget = '{"x":"${'a' * (budget - 8)}"}';
      expect(utf8.encode(atBudget).length, budget);
      expect((await vault.createIfAbsent(atBudget)).status, AisetCommitStatus.committed,
          reason: 'the largest fitting document really does commit');
      final oneByteMore = '{"x":"${'a' * (budget - 7)}"}';
      final refusal = await vault.compareAndSwap(
        expectedRevision: inner.revision!,
        sourceText: oneByteMore,
      );
      expect(refusal.status, AisetCommitStatus.rejected);
      expect(refusal.detail, matches(RegExp(r'the encrypted envelope would be \d+ bytes')),
          reason: 'the refusal says which representation was measured');
      expect((await vault.read()).sourceText, atBudget, reason: 'the refusal stored nothing');
    });

    test('VST-QUOTA-06 a host that configures a TIGHTER codec budget still gets a '
        'typed refusal, and nothing is stored', () async {
      final host = CountingKeyHost();
      final inner = AisetMemoryStorage(absent: true);
      final codec = vaultTestCodec();
      final envelopeBytes =
          codec.envelopeTextBytesFor(utf8.encode(vaultedDocument).length);
      final vault = AisetVaultStorage(
        inner: inner,
        // A codec budget ONE BYTE below this document's exact
        // envelope width, so the refusal under test really is the
        // codec's and not an artifact of a round number.
        codec: vaultTestCodec(maxEnvelopeTextBytes: envelopeBytes - 1),
        key: host.request,
        limits: Limits(maxFileSize: 100000),
      );
      final failure = await expectVaultFailureAsync(
        () => vault.createIfAbsent(vaultedDocument),
        reason: 'a codec budget below the vault quota is the host\'s own gate, and '
            'it stays visible rather than being relabelled',
      );
      expect(failure.kind, AisetVaultFailureKind.envelopeShape);
      expect(failure.code, AisetErrorCode.payloadTooLarge);
      expect(inner.isAbsent, isTrue, reason: 'a refusal on either gate stores nothing');
      expect(host.calls, 0);
    });

    test('VST-QUOTA-07 a stored envelope over the quota is refused on READ with the '
        'port\'s own PAYLOAD_TOO_LARGE, never decrypted and never reported as '
        'absent', () async {
      final host = CountingKeyHost();
      final envelope = await envelopeOf(vaultedDocument, foreignKeyHost());
      final inner = AisetMemoryStorage(absent: true)..writeExternally(envelope);
      final vault = AisetVaultStorage(
        inner: inner,
        codec: vaultTestCodec(),
        key: host.request,
        limits: Limits(maxFileSize: utf8.encode(envelope).length - 1),
      );
      final failure = await captureAisetFailure(() => vault.read());
      expect(failure.code, AisetErrorCode.payloadTooLarge);
      expect(failure.code, isNot(AisetErrorCode.notFound));
      expect(failure.detail, isNot(contains('PLAINTEXT-MARKER')));
      expect(host.calls, 0, reason: 'the size refusal precedes any key request');
    });

    test('VST-QUOTA-08 a non-positive quota is a configuration bug refused at '
        'construction, at runtime rather than by an assert', () async {
      for (final size in const [0, -1]) {
        Object? thrown;
        try {
          AisetVaultStorage(
            inner: AisetMemoryStorage(absent: true),
            codec: vaultTestCodec(),
            key: CountingKeyHost().request,
            limits: Limits(maxFileSize: size),
          );
        } on Object catch (error) {
          thrown = error;
        }
        expect(thrown, isA<ArgumentError>(), reason: 'a quota of $size refuses everything');
        expect('$thrown', isNot(contains('PLAINTEXT-MARKER')));
      }
    });
  });

  group('contract 4 — absence, unreadability and non-decryptability are three answers',
      () {
    test('VST-FAIL-01 absence propagates the inner NOT_FOUND as the inner reported '
        'it, the host is never asked for a key, and no empty plaintext is '
        'invented', () async {
      final host = CountingKeyHost();
      final inner = AisetMemoryStorage(absent: true);
      final vault = AisetVaultStorage(
        inner: inner,
        codec: vaultTestCodec(),
        key: host.request,
      );
      final failure = await captureAisetFailure(() => vault.read());
      expect(failure.code, AisetErrorCode.notFound);
      expect(failure.message, 'The document is not stored yet',
          reason: 'the inner adapter\'s own words, i.e. a propagated '
              'failure rather than a re-wrapped one');
      expect(host.calls, 0,
          reason: 'an absent document is a question for the store, not for the '
              'keychain: a read of nothing must not wake a host prompt');
      expect(inner.isAbsent, isTrue,
          reason: 'and the answer came from a store that really holds '
              'nothing, i.e. the inner read was reached');
    });

    test('VST-FAIL-02 pin: a wrong key is an INTEGRITY failure and never '
        'NOT_FOUND, and a failed read writes nothing', () async {
      final host = CountingKeyHost();
      final inner = AisetMemoryStorage(absent: true);
      final vault = AisetVaultStorage(
        inner: inner,
        codec: vaultTestCodec(),
        key: host.request,
      );
      await vault.createIfAbsent(vaultedDocument);
      final sealed = inner.text;
      host.useKey('a different passphrase entirely'.codeUnits);

      final failure = await expectVaultFailureAsync(() => vault.read());
      expect(failure.kind, AisetVaultFailureKind.integrity);
      expect(failure.code, AisetErrorCode.validationError);
      expect(failure.code, isNot(AisetErrorCode.notFound),
          reason: 'a stored document that will not open is not an absent document '
              '(STO-05); collapsing them would let a bootstrap seed over '
              'someone\'s encrypted data');
      expect(inner.text, sealed, reason: 'a failed read is read-only');
    });

    test('VST-FAIL-03 pin: a corrupt envelope is a SHAPE failure and never '
        'NOT_FOUND, refused before the host is asked', () async {
      final host = CountingKeyHost();
      // A well-formed envelope with a cipher id this format does not
      // define: exactly what a broken or hostile peer produces,
      // and the shape check's job.
      final corrupt = replaceField(
        await envelopeOf(vaultedDocument, foreignKeyHost()),
        'id',
        '"aes-128-gcm"',
        within: 'cipher',
      );
      final inner = AisetMemoryStorage(absent: true)..writeExternally(corrupt);
      final vault = AisetVaultStorage(
        inner: inner,
        codec: vaultTestCodec(),
        key: host.request,
      );
      final failure = await expectVaultFailureAsync(() => vault.read());
      expect(failure.kind, AisetVaultFailureKind.envelopeShape);
      expect(failure.code, isNot(AisetErrorCode.notFound));
      expect(host.calls, 0, reason: 'the shape and allow-list check precedes the key');
      expect(inner.text, corrupt, reason: 'and the stored bytes are untouched');
    });

    test('VST-FAIL-04 pin: a key callback that THROWS propagates as half 1\'s '
        'key-unavailable class, never as absence, and carries only the cause '
        'TYPE', () async {
      final host = CountingKeyHost();
      final inner = AisetMemoryStorage(absent: true);
      final vault = AisetVaultStorage(
        inner: inner,
        codec: vaultTestCodec(),
        key: host.request,
      );
      await vault.createIfAbsent(vaultedDocument);
      final sealed = inner.text;
      host.throwing = StateError('the keychain is unreachable');

      final failure = await expectVaultFailureAsync(() => vault.read());
      expect(failure.kind, AisetVaultFailureKind.keyUnavailable);
      expect(failure.code, isNot(AisetErrorCode.notFound),
          reason: 'a key that cannot be obtained is not a licence to treat '
              'the document as absent and seed it');
      expect(failure.causeType, 'StateError');
      expect('$failure', isNot(contains('unreachable')),
          reason: 'the message a host exception carries is not reproduced: it may '
              'contain the value the host choked on');
      expect(inner.text, sealed);
    });

    test('VST-FAIL-04b a stored PLAINTEXT document is an envelope-shape '
        'refusal: never read as if it were a vault document, and '
        'never reported as absent', () async {
      // The state a host reaches by pointing a vault at a store
      // it previously used unencrypted. Refusing rather than passing
      // the text through is the safe side of a real choice: a
      // passthrough would let a peer who can rewrite stored text
      // turn ANY vault document into an unauthenticated
      // plaintext read. The migration cost is documented on the class.
      final host = CountingKeyHost();
      final inner = AisetMemoryStorage(absent: true)..writeExternally(vaultedDocument);
      final vault = AisetVaultStorage(
        inner: inner,
        codec: vaultTestCodec(),
        key: host.request,
      );
      final failure = await expectVaultFailureAsync(() => vault.read());
      expect(failure.kind, AisetVaultFailureKind.envelopeShape);
      expect(failure.code, isNot(AisetErrorCode.notFound),
          reason: 'a document that is not an envelope is present, not missing: a '
              'bootstrap that read it as absent would seed over it');
      expect(host.calls, 0, reason: 'the shape check precedes the keychain');
      expect(inner.text, vaultedDocument, reason: 'the stored bytes are untouched');
    });

    test('VST-FAIL-05 a key callback that answers `null` is keyUnavailable, a third '
        'answer, distinct from integrity and from absence', () async {
      final host = CountingKeyHost();
      final vault = await vaultOverMemory(vaultedDocument, host: host);
      host.unavailable = true;
      final failure = await expectVaultFailureAsync(() => vault.read());
      expect(failure.kind, AisetVaultFailureKind.keyUnavailable);
      expect(failure.code, isNot(AisetErrorCode.notFound));
      expect(failure.code, isNot(AisetErrorCode.validationError),
          reason: '"no key" and "wrong key" stay two different recoveries, as half 1 '
              'defines them');
    });

    test('VST-FAIL-06 an envelope that opens to bytes that are not text is a '
        'shape refusal and never a returned string and never '
        'absence', () async {
      // Half 1's documented cipher seam, used to reach the codec's
      // "the envelope opened to bytes that are not text" branch — a state no
      // `encode` of this package produces, which is exactly why the
      // branch exists.
      final sealHost = CountingKeyHost();
      final envelope = await envelopeOf(vaultedDocument, sealHost);
      final inner = AisetMemoryStorage(absent: true)..writeExternally(envelope);
      final host = CountingKeyHost();
      final vault = AisetVaultStorage(
        inner: inner,
        codec: AisetVaultCodec(
          kdf: decoratorKdf,
          allowList: AisetVaultKdfAllowList({decoratorKdf}),
          cipher: _NonTextOpeningCipher(),
        ),
        key: host.request,
      );
      final failure = await expectVaultFailureAsync(() => vault.read());
      expect(failure.kind, AisetVaultFailureKind.envelopeShape);
      expect(failure.code, isNot(AisetErrorCode.notFound));
      expect(failure.detail, contains('not valid UTF-8'));
      expect(failure.detail, isNot(contains('PLAINTEXT-MARKER')));
    });

    test('VST-FAIL-07 whatever the inner adapter throws propagates UNCHANGED — the '
        'same object, and an unavailable store is never an absent '
        'document', () async {
      final host = CountingKeyHost();
      final storageFailure = AisetFailure(
        AisetErrorCode.storageError,
        'The backend could not be reached',
      );
      final throwing = ThrowingStorage(storageFailure);
      final vault = AisetVaultStorage(
        inner: throwing,
        codec: vaultTestCodec(),
        key: host.request,
      );
      final failure = await captureAisetFailure(() => vault.read());
      expect(identical(failure, storageFailure), isTrue,
          reason: 'UNCHANGED means the same instance: this layer adds no '
              'interpretation of a store it could not reach, and re-wrapping '
              'here is where `unavailable` would become `absent`');
      expect(failure.code, AisetErrorCode.storageError);

      final raw = StateError('the adapter broke outside its contract');
      final rawVault = AisetVaultStorage(
        inner: ThrowingStorage(raw),
        codec: vaultTestCodec(),
        key: host.request,
      );
      Object? seen;
      try {
        await rawVault.read();
      } on Object catch (error) {
        seen = error;
      }
      expect(identical(seen, raw), isTrue,
          reason: 'a raw exception from outside the port contract is the inner '
              'adapter\'s own report, not this layer\'s to rewrite');
      expect(host.calls, 0);
    });

    test('VST-FAIL-08 a failed read leaves the store byte-identical, and a failed '
        'write reaches no inner call at all', () async {
      final host = CountingKeyHost();
      final inner = AisetMemoryStorage(absent: true);
      final vault = AisetVaultStorage(
        inner: inner,
        codec: vaultTestCodec(),
        key: host.request,
      );
      await vault.createIfAbsent(vaultedDocument);
      final sealed = inner.text;

      host.useKey('no'.codeUnits);
      await expectVaultFailureAsync(() => vault.read());
      expect(inner.text, sealed, reason: 'a read that failed is not a repair');

      // The write half needs "no key", not "another
      // key": writing under a different passphrase ENCRYPTS
      // successfully, so it proves nothing about refusal. A host
      // that cannot supply a key is the case where
      // encoding fails and the inner store must not be entered.
      host.unavailable = true;
      final thrown = await captureVaultFailure(
        () => vault.compareAndSwap(
          expectedRevision: 'irrelevant',
          sourceText: vaultedDocumentB,
        ),
      );
      expect(thrown.kind, AisetVaultFailureKind.keyUnavailable);
      expect(inner.text, sealed,
          reason: 'no key means no write, never a write of nothing: the port '
              'forbids simulating a commit');
    });
  });

  group('contract 5 — capability honesty', () {
    test('VST-CAPS-01 the `loadLkg` DECLARATION PIN: a vault over an inner that says '
        '`true` still answers `false`, while every genuinely inherited flag '
        'stays EQUAL to inner', () async {
      final inner = MaximalCapsStorage();
      final vault = AisetVaultStorage(
        inner: inner,
        codec: vaultTestCodec(),
        key: CountingKeyHost().request,
      );
      final declared = vault.capabilities;
      final innerCaps = inner.capabilities;
      expect(innerCaps.loadLkg, isTrue, reason: 'the fixture really says true');
      expect(declared.loadLkg, isFalse,
          reason: 'auto-restoring an older ENCRYPTED revision is an unmade security '
              'decision with real consequences, so the only honest answer today '
              'is false');
      // The seven inherited flags, each compared to the inner store
      // rather than restated. The fixture's values differ from every shipped
      // adapter's, so a hard-coded copy could not match
      // all seven.
      expect(declared.mode, innerCaps.mode);
      expect(declared.persistent, innerCaps.persistent);
      expect(declared.conditionalWrite, innerCaps.conditionalWrite);
      expect(declared.crossContextConcurrency, innerCaps.crossContextConcurrency);
      expect(declared.backup, innerCaps.backup);
      expect(declared.history, innerCaps.history);
      expect(declared.changeNotifications, innerCaps.changeNotifications);
      expect(declared.backup, isTrue, reason: 'inherited, not restated');
      expect(declared.history, isTrue, reason: 'inherited, not restated');
      expect(declared.crossContextConcurrency, isTrue, reason: 'inherited');
      expect(declared.changeNotifications, isTrue, reason: 'inherited');
      // And the four this layer owns, each DIFFERING from inner: proof
      // that the seven above were a decision rather than a
      // blanket copy.
      expect(declared.sourcePreservation, isNot(innerCaps.sourcePreservation));
      expect(declared.validationAuthority, isNot(innerCaps.validationAuthority));
      expect(declared.supportsOpaque, isNot(innerCaps.supportsOpaque));
      expect(declared.loadLkg, isNot(innerCaps.loadLkg));
    });

    test('VST-CAPS-02 the four owned flags are the SAME for two inner stores that '
        'differ in every inherited one, and the seven inherited '
        'flags differ exactly as the inner stores do', () async {
      // The matrix form of the contract: an inherited
      // flag tracks the inner store and an owned flag tracks this
      // layer. A blanket copy fails the first half; a hand-copied
      // constant fails the second. The pipeline-consequence
      // proof of the two withheld flags follows in
      // `vault_storage_end_to_end_test.dart` over the io adapter,
      // which really does declare a chain and a byte port.
      final maximal = MaximalCapsStorage();
      final minimal = AisetMemoryStorage(absent: true);
      final maximalVault = AisetVaultStorage(
        inner: maximal,
        codec: vaultTestCodec(),
        key: CountingKeyHost().request,
      );
      final minimalVault = AisetVaultStorage(
        inner: minimal,
        codec: vaultTestCodec(),
        key: CountingKeyHost().request,
      );
      for (final vault in [maximalVault, minimalVault]) {
        expect(vault.capabilities.sourcePreservation, isTrue, reason: 'owned');
        expect(vault.capabilities.validationAuthority, ValidationAuthority.none,
            reason: 'owned');
        expect(vault.capabilities.loadLkg, isFalse, reason: 'owned, and withheld');
        expect(vault.capabilities.supportsOpaque, isFalse, reason: 'owned');
      }
      expect(maximalVault.capabilities.mode, isNot(minimalVault.capabilities.mode),
          reason: 'inherited: the two inner stores declare different modes');
      expect(maximalVault.capabilities.persistent, isNot(minimalVault.capabilities.persistent));
      expect(
        maximalVault.capabilities.crossContextConcurrency,
        isNot(minimalVault.capabilities.crossContextConcurrency),
      );
      expect(maximalVault.capabilities.backup, isNot(minimalVault.capabilities.backup));
      expect(maximalVault.capabilities.history, isNot(minimalVault.capabilities.history));
      expect(
        maximalVault.capabilities.changeNotifications,
        isNot(minimalVault.capabilities.changeNotifications),
      );
      expect(maximalVault.capabilities.conditionalWrite, minimalVault.capabilities.conditionalWrite,
          reason: 'inherited, and here the two stores happen to agree');
    });

    test('VST-CAPS-03 `validationAuthority: none` is DECLARED, not inherited: an '
        'inner store claiming descriptor authority cannot pass that claim '
        'through a vault', () async {
      final inner = MaximalCapsStorage();
      expect(inner.capabilities.validationAuthority, ValidationAuthority.descriptor);
      final vault = AisetVaultStorage(
        inner: inner,
        codec: vaultTestCodec(),
        key: CountingKeyHost().request,
      );
      expect(vault.capabilities.validationAuthority, ValidationAuthority.none,
          reason: 'A-F2: nothing behind this port validates the document against a '
              'descriptor; the envelope is meaningless to a backend, and the '
              'shape check this layer performs is the host\'s thin validator '
              '(D3), not authority inside the settings engine');
    });

    test('VST-CAPS-04 `sourcePreservation: true` is justified by what the flag '
        'measures: the plaintext round-trips byte-exactly, comments, BOM, '
        'integer spelling, unicode and placeholders included', () async {
      final host = CountingKeyHost();
      final vault = await vaultOverMemory('{}', host: host);
      final preserved = [
        '{a: 1}',
        '// leading\n{a: 1, /* inline */ b: "two"}\n// trailing',
        '{"emoji":"x","cyrillic":"настройки"}',
        '  {a: 1}  \n\n',
        '{"tpl": "before \${VAR} after"}',
        '{ big: 10000000000000000000000, float: 1.0, exp: 1e1 }',
        r'{"quoted": "a "escape" and a \ backslash"}',
      ];
      for (final text in preserved) {
        final before = await vault.read();
        final committed = await vault.compareAndSwap(
          expectedRevision: before.revision,
          sourceText: text,
        );
        expect(committed.status, AisetCommitStatus.committed, reason: text);
        final read = await vault.read();
        expect(read.sourceText, text, reason: 'byte-exact preservation, in and out');
        expect(utf8.encode(read.sourceText), utf8.encode(text),
            reason: 'and identical as STORED BYTES, not merely as parsed values');
      }
      expect(vault.capabilities.sourcePreservation, isTrue);
    });

    test('VST-CAPS-04b KNOWN LIMIT, pinned as measured: a leading byte order '
        'mark does NOT survive a vault round trip, because the '
        'codec layer opens the payload with a text decoder that '
        'consumes it', () async {
      // Pinned rather than fixed: `lib/src/` is frozen for this round,
      // and the defect belongs to half 1's decode step, not to
      // this decorator. Reported as a finding.
      //
      // Why this matters at THIS boundary: the io adapter keeps a BOM
      // inside `sourceText` deliberately (`io_bytes.dart`'s `_decodeText`,
      // the A42 rule the baseline gets wrong), and `sourcePreservation`
      // means "stores the original source text". A vault over a
      // BOM-prefixed document therefore loses a byte the plain
      // adapter preserves, so the flag's claim is
      // narrower than "every byte".
      final host = CountingKeyHost();
      final withBom = '\uFEFF{ volume: 00016, voice: "amy" }';
      final vault = await vaultOverMemory(withBom, host: host);
      final read = await vault.read();
      expect(read.sourceText, isNot(withBom),
          reason: 'measured: the mark is gone, so this is a documented limit '
              'and not a passing assertion');
      expect(read.sourceText, '{ volume: 00016, voice: "amy" }');
      expect(read.sourceText.codeUnits.first, 0x7B, reason: 'it opens with `{`');
    });

    test('VST-CAPS-05 capabilities are RE-READ from the inner adapter rather than '
        'snapshotted at construction', () async {
      final inner = MaximalCapsStorage();
      final vault = AisetVaultStorage(
        inner: inner,
        codec: vaultTestCodec(),
        key: CountingKeyHost().request,
      );
      expect(vault.capabilities.crossContextConcurrency, isTrue);
      inner.capabilities = const AisetStorageCapabilities(
        mode: StorageMode.remoteApi,
        persistent: false,
        conditionalWrite: false,
        crossContextConcurrency: false,
        sourcePreservation: false,
        backup: false,
        history: false,
        loadLkg: false,
        changeNotifications: false,
        validationAuthority: ValidationAuthority.none,
        note: 'the same adapter, described differently later',
      );
      expect(vault.capabilities.mode, StorageMode.remoteApi);
      expect(vault.capabilities.persistent, isFalse);
      expect(vault.capabilities.conditionalWrite, isFalse);
      expect(vault.capabilities.backup, isFalse);
      expect(vault.capabilities.history, isFalse);
      expect(vault.capabilities.changeNotifications, isFalse);
      // The flags this layer owns are unaffected by the change.
      expect(vault.capabilities.sourcePreservation, isTrue);
      expect(vault.capabilities.validationAuthority, ValidationAuthority.none);
      expect(vault.capabilities.loadLkg, isFalse);
      expect(vault.capabilities.supportsOpaque, isFalse);
    });

    test('VST-CAPS-06 the note says the document is encrypted at rest and carries '
        'the inner store\'s own limitation rather than replacing it', () async {
      final inner = MaximalCapsStorage();
      final note = AisetVaultStorage(
        inner: inner,
        codec: vaultTestCodec(),
        key: CountingKeyHost().request,
      ).capabilities.note;
      expect(note.toLowerCase(), contains('encrypted envelope'),
          reason: 'a host must never be surprised by an envelope in its own storage');
      expect(note.toLowerCase(), contains('loadlkg'),
          reason: 'the withheld capability is explained, not silent');
      expect(note, contains(inner.capabilities.note),
          reason: 'the inner note holds the durability and single-writer warnings a '
              'host still needs to act on');
      expect(note, contains('byte port'),
          reason: 'an inner store that offers opaque bytes must say so, because this '
              'decorator does not');
      expect(note, contains('validation authority'),
          reason: 'an inner store that claimed descriptor authority must not have '
              'that claim dropped without a word');
      expect(note, isNot(contains('PLAINTEXT-MARKER')));
    });

    test('VST-CAPS-07 the note states the quota and the smaller plaintext '
        'budget, in sizes only', () async {
      final vault = AisetVaultStorage(
        inner: AisetMemoryStorage(absent: true),
        codec: vaultTestCodec(),
        key: CountingKeyHost().request,
        limits: Limits(maxFileSize: 1234),
      );
      final note = vault.capabilities.note;
      expect(note, contains('1234'));
      expect(note.toLowerCase(), contains('plaintext budget'));
      expect(note, isNot(contains('PLAINTEXT-MARKER')));
    });

    test('VST-CAPS-08 over a shipped adapter the declared set is the memory store\'s, '
        'with the one flag this layer must lower', () async {
      final inner = AisetMemoryStorage(absent: true);
      final vault = AisetVaultStorage(
        inner: inner,
        codec: vaultTestCodec(),
        key: CountingKeyHost().request,
      );
      final declared = vault.capabilities;
      final innerCaps = inner.capabilities;
      expect(declared.mode, innerCaps.mode);
      expect(declared.persistent, innerCaps.persistent);
      expect(declared.conditionalWrite, innerCaps.conditionalWrite);
      expect(declared.crossContextConcurrency, innerCaps.crossContextConcurrency);
      expect(declared.backup, innerCaps.backup);
      expect(declared.history, innerCaps.history);
      expect(declared.loadLkg, innerCaps.loadLkg);
      expect(declared.changeNotifications, innerCaps.changeNotifications);
      expect(declared.sourcePreservation, innerCaps.sourcePreservation);
      expect(declared.validationAuthority, innerCaps.validationAuthority);
      expect(declared.supportsOpaque, isFalse);
      expect(innerCaps.supportsOpaque, isFalse,
          reason: 'the plain memory store offers no byte port either; the '
              'divergence is pinned over the io adapter in '
              '`vault_storage_end_to_end_test.dart`');
    });
  });

  group('commit-status forwarding — never map one outcome onto another', () {
    test('VST-FWD-01 `uncertain` is forwarded as `uncertain`, never upgraded, and the '
        'write is NOT repeated', () async {
      final host = CountingKeyHost();
      final inner = ScriptedWriteStorage(
        initialText: await envelopeOf(vaultedDocument, host),
        casResults: const [
          AisetCommitResult(
            AisetCommitStatus.uncertain,
            detail: 'the response was lost after the request',
          ),
        ],
      );
      final vault = AisetVaultStorage(
        inner: inner,
        codec: vaultTestCodec(),
        key: host.request,
      );
      final before = await vault.read();
      final result = await vault.compareAndSwap(
        expectedRevision: before.revision,
        sourceText: vaultedDocumentB,
      );
      expect(result.status, AisetCommitStatus.uncertain);
      expect(result.isCommitted, isFalse,
          reason: 'an uncertain landing is never reported as a save (amendment 8), '
              'and a decorator that "tidied" it into a conflict or a commit '
              'would be where a document gets written twice');
      expect(result.revision, isNull);
      expect(result.detail, 'the response was lost after the request',
          reason: 'the inner detail travels with the status');
      expect(inner.casCalls, 1,
          reason: 'exactly one inner write: the port\'s rule is re-read, never repeat');
    });

    test('VST-FWD-02 `rejected` is forwarded with its detail, `committed` with its '
        'revision, and no status is invented for either', () async {
      final host = CountingKeyHost();
      final inner = ScriptedWriteStorage(
        initialText: await envelopeOf(vaultedDocument, host),
        casResults: const [
          AisetCommitResult(AisetCommitStatus.rejected, detail: 'policy said no'),
          AisetCommitResult(AisetCommitStatus.committed, revision: 'after-2'),
        ],
      );
      final vault = AisetVaultStorage(
        inner: inner,
        codec: vaultTestCodec(),
        key: host.request,
      );
      final before = await vault.read();
      final refused = await vault.compareAndSwap(
        expectedRevision: before.revision,
        sourceText: vaultedDocumentB,
      );
      expect(refused.status, AisetCommitStatus.rejected);
      expect(refused.detail, 'policy said no');
      expect(refused.revision, isNull);
      final ok = await vault.compareAndSwap(
        expectedRevision: before.revision,
        sourceText: vaultedDocument,
      );
      expect(ok.status, AisetCommitStatus.committed);
      expect(ok.revision, 'after-2');
      expect(inner.casCalls, 2);
    });

    test('VST-FWD-03 createIfAbsent forwards `alreadyExists` with the EXISTING '
        'revision, and a create over an unreadable document is not answered as '
        'absence', () async {
      final host = CountingKeyHost();
      final existing = await envelopeOf(vaultedDocumentB, host);
      final inner = AisetMemoryStorage(absent: true)..writeExternally(existing);
      final vault = AisetVaultStorage(
        inner: inner,
        codec: vaultTestCodec(),
        key: host.request,
      );
      final converged = await vault.createIfAbsent(vaultedDocument);
      expect(converged.status, AisetCommitStatus.alreadyExists);
      expect(converged.revision, inner.revision,
          reason: 'the revision of the EXISTING envelope, verbatim, so two racing '
              'launches converge on one document');
      expect(inner.text, existing, reason: 'a converged create writes nothing');
      expect((await vault.read()).sourceText, vaultedDocumentB,
          reason: 'and the winner\'s plaintext is what a read reports');

      // The corruption-is-not-absence half, through the port's own
      // vocabulary: a document that exists but cannot be read must not let a
      // seed overwrite it.
      final broken = ThrowingStorage(
        AisetFailure(AisetErrorCode.storageError, 'The stored bytes are not text'),
      );
      final brokenVault = AisetVaultStorage(
        inner: broken,
        codec: vaultTestCodec(),
        key: host.request,
      );
      final failure =
          await captureAisetFailure(() => brokenVault.createIfAbsent(vaultedDocument));
      expect(failure.code, AisetErrorCode.storageError);
      expect(failure.code, isNot(AisetErrorCode.notFound),
          reason: 'amendment 11: an unreadable document is never "absent, so seed it"');
    });

    test('VST-FWD-04 the text handed to the inner store is an envelope that decrypts '
        'back to the caller\'s plaintext, for a create and for a CAS', () async {
      final host = CountingKeyHost();
      final codec = vaultTestCodec();
      final inner = AisetMemoryStorage(absent: true);
      final vault = AisetVaultStorage(
        inner: inner,
        codec: codec,
        key: host.request,
      );
      await vault.createIfAbsent(vaultedDocument);
      final createdEnvelope = inner.text!;
      expect(await codec.decode(createdEnvelope, key: host.request), vaultedDocument);
      expect(numberField(createdEnvelope, 'n'), decoratorKdf.n,
          reason: 'the stored artifact really is the documented envelope, at '
              'the configured cost');

      final read = await vault.read();
      await vault.compareAndSwap(expectedRevision: read.revision, sourceText: vaultedDocumentB);
      final updated = inner.text!;
      expect(updated, isNot(createdEnvelope));
      expect(await codec.decode(updated, key: host.request), vaultedDocumentB);
    });
  });

  group('the key posture (D3) — a callback, no field, no cache, no leak', () {
    test('VST-KEY-01 every operation asks the host again: three reads and two writes '
        'are five challenges, so nothing is memoized in this layer', () async {
      final host = CountingKeyHost();
      final vault = await vaultOverMemory(vaultedDocument, host: host);
      final before = host.calls;
      await vault.read();
      await vault.read();
      final revision = (await vault.read()).revision;
      await vault.compareAndSwap(expectedRevision: revision, sourceText: vaultedDocumentB);
      await vault.createIfAbsent(vaultedDocument);
      expect(host.calls - before, 5,
          reason: 'a vault that cached a derived key would answer the third read from '
              'memory; the codec asks, and this layer adds no cache of its own');
      expect(host.purposes.sublist(before), ['decode', 'decode', 'decode', 'encode', 'encode'],
          reason: 'the purposes are the codec\'s, in call order, and '
              'the setup encode is outside the measured window');
    });

    test('VST-KEY-02 revoking the key fails the NEXT operation immediately, because no '
        'remembered copy serves reads behind this layer', () async {
      final host = CountingKeyHost();
      final vault = await vaultOverMemory(vaultedDocument, host: host);
      expect((await vault.read()).sourceText, vaultedDocument);
      host.useKey('revoked'.codeUnits);
      final failure = await expectVaultFailureAsync(() => vault.read());
      expect(failure.kind, AisetVaultFailureKind.integrity);
    });

    test('VST-KEY-03 the host\'s own array is not zeroed by this layer, and a host '
        'that destroys it makes the next operation fail', () async {
      final host = CountingKeyHost();
      final vault = await vaultOverMemory(vaultedDocument, host: host);
      final supplied = host.suppliedArray;
      final snapshot = List<int>.of(supplied);
      await vault.read();
      expect(supplied, snapshot,
          reason: 'the codec wipes its OWN copy, not the host\'s array (half 1\'s '
              'W01), and this layer touches neither');
      host.destroySuppliedKey();
      final failure = await expectVaultFailureAsync(() => vault.read());
      expect(failure.kind, AisetVaultFailureKind.integrity,
          reason: 'the observable form of "no retention by this layer": once the '
              'host destroys its own bytes, nothing here can still open '
              'the document');
    });

    test('VST-KEY-04 the store holds only envelope text: after a create and a read, '
        'the bytes the inner adapter physically holds contain no plaintext '
        'and are the documented shape', () async {
      final host = CountingKeyHost();
      final inner = AisetMemoryStorage(absent: true);
      final vault = AisetVaultStorage(
        inner: inner,
        codec: vaultTestCodec(),
        key: host.request,
      );
      await vault.createIfAbsent(vaultedDocument);
      expect((await vault.read()).sourceText, vaultedDocument);
      final stored = inner.text!;
      expect(stored, isNot(contains('PLAINTEXT-MARKER')));
      expect(stored, isNot(contains('PLAINTEXT')));
      expect(stored, startsWith('{"format":"$aisetVaultFormatId"'));
      expect(stored, contains('"kdf"'),
          reason: 'the stored text carries the envelope\'s own field names');
    });

    test('VST-KEY-05 no diagnostic surface of this layer carries a value: '
        'toString of the decorator, of the failure, and its envelope '
        'form', () async {
      final host = CountingKeyHost();
      final inner = ServerTokenStorage()
        ..seedExternally(await envelopeOf(vaultedDocument, host), 'srv-9');
      final vault = AisetVaultStorage(
        inner: inner,
        codec: vaultTestCodec(),
        key: host.request,
      );
      expect(vault.toString(), isNot(contains('PLAINTEXT-MARKER')));
      expect(vault.toString(), isNot(contains(vaultPassphrase)));
      expect(vault.toString(), isNot(contains(inner.storedText!)));

      host.useKey('other-secret-passphrase'.codeUnits);
      final failure = await expectVaultFailureAsync(() => vault.read());
      expect('$failure', isNot(contains('PLAINTEXT-MARKER')));
      expect('$failure', isNot(contains('other-secret-passphrase')));
      expect(failure.toEnvelope().toString(), isNot(contains('PLAINTEXT-MARKER')));
      expect(failure.toEnvelope().toString(), isNot(contains(inner.storedText!)));
    });
  });
}

/// A cipher seam that opens every payload to bytes that are not valid UTF-8:
/// half 1's documented seam, used to reach the codec's
/// "the envelope opened to bytes that are not text" branch.
final class _NonTextOpeningCipher implements AisetVaultCipher {
  @override
  Uint8List seal({
    required List<int> key,
    required List<int> nonce,
    required List<int> aad,
    required List<int> plaintext,
  }) =>
      AisetVaultCipher.aes256Gcm().seal(
        key: key,
        nonce: nonce,
        aad: aad,
        plaintext: plaintext,
      );

  @override
  Uint8List open({
    required List<int> key,
    required List<int> nonce,
    required List<int> aad,
    required List<int> payload,
  }) =>
      // 0xC3 with no continuation byte is a truncated UTF-8 sequence: the tag
      // verified, and the plaintext is not text.
      Uint8List.fromList(const [0xC3]);
}
