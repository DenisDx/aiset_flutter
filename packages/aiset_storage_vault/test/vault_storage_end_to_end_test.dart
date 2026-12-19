// P6b-II-E2E — the decorator over REAL inner adapters and the REAL
// pipeline: bootstrap, load, edit, validate, apply, reread.
//
// The three inners here are shipped adapters, not hand-written ports:
//
//   * `AisetMemoryStorage` — core's own text-port memory store;
//   * `AisetNativeFileStorage` — a real file in a temp directory, with
//     its `.back` chain, its `AisetBackupChain` interface, its real
//     `maxFileSize` enforcement over the stored bytes, and its real
//     `loadedFrom` default (which is `file`, i.e. the trap contract 2
//     exists for);
//   * `AisetRemoteDocumentApiStorage` — the shipped remote text-port
//     profile, driven over its own shipped `AisetFakeTransport`.
//     This is contract 1's pin (iv) tested against the real adapter
//     rather than against a fixture that merely resembles one, and it is
//     also the only inner here that produces
//     `AisetCommitStatus.uncertain` from its own documented wire
//     behaviour instead of from a scripted answer.
//
// On pin (iv) specifically, measured rather than assumed:
// the profile derives its revision from the STORED BYTES on a read
// (`document_profile_storage.dart:352`, with the `ETag` used only as a
// cross-check that the body was not altered in transit) and from the
// `ETag` verbatim on a write (`:387-398`). So for any
// server that honours the wire contract the two agree, and an
// adapter whose write token is an arbitrary server-chosen string
// is not a coherent backend — it is one that contradicts its own
// cross-check. What this file therefore pins, over the real profile,
// is the property the contract is actually about: the
// revision this layer reports is ALWAYS the inner adapter's own,
// including when the inner adapter's own story is a failure — a
// server token the profile cannot reconcile, and a conditional save
// the profile cannot confirm. In neither case does this
// layer substitute a revision of its own, and in neither
// case does a remote failure reach the caller as absence.
//
// The engine-facing assertions go through `AisetBootstrap` and
// `AisetService.applyOperations`, the same entry points the shipped editor
// and the functional suites use, so "the engine and the peer never see
// the document" is a statement about the pipeline, not about this
// package.
//
// Platform: this file is VM-only. `dart:io` temp directories and
// `aiset_storage_io` need `dart:io`, and `dart:io` is what makes a fake
// transport able to carry real response BYTES — which the
// `document_api` profile requires of its transport and reads as
// `STORAGE_ERROR` without. The decorator itself is platform-neutral — pure
// Dart, no `dart:io`, no FFI, no Flutter — which is why every claim here has
// a twin in `vault_storage_contract_test.dart` that runs on both platforms
// over the memory adapter.
//
// Cases:
//   VST-E2E-MEM-01..05   the pipeline over memory;
//   VST-E2E-IO-01..05    the pipeline over a real file, including the two
//                        capability flags this layer withholds and the live
//                        pipeline gates that read them;
//   VST-E2E-RMT-01..03   the shipped remote profile, including the
//                        `uncertain` conditional save it produces from its
//                        own documented wire behaviour.
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:aiset_core/aiset_core.dart'
    show
        AisetBootstrap,
        AisetBootstrapSourceLocal,
        AisetBootstrapSourceMemory,
        AisetBootstrapSourceRemoteApi,
        AisetCommitStatus,
        AisetDocumentRegistration,
        AisetErrorCode,
        AisetLoadLkgOutcome,
        AisetMemoryStorage,
        AisetOperation,
        AisetOperationKind,
        AisetRemoteProfile,
        AisetService,
        AisetStorage,
        Limits,
        Principal,
        Resolver,
        ValidationAuthority,
        sourceRevisionOfBytes;
import 'package:aiset_remote/aiset_remote.dart'
    show
        AisetFakeTransport,
        AisetRemoteConfig,
        AisetRemoteDocumentApiStorage,
        RemoteRequest,
        RemoteResponse;
import 'package:aiset_storage_io/aiset_storage_io.dart'
    show AisetNativeFileSettings, AisetNativeFileStorage;
import 'package:aiset_storage_vault/aiset_storage_vault.dart';
import 'package:test/test.dart';

import 'test_utils.dart' show expectVaultFailureAsync;
import 'vault_storage_contract_test.dart'
    show captureAisetFailure, captureVaultFailure, envelopeOf;
import 'vault_storage_fakes.dart';

/// The document id every case registers under.
const String doc = 'cfg';

/// The minimal descriptor both pipelines validate against: one integer
/// and one string.
const String descriptor = '{ descriptor_version: "1.0", root: { type: "object", children: {'
    ' volume: { type: "int", minimum: 0, maximum: 100 },'
    ' gain: { type: "int", minimum: 0, maximum: 100 },'
    ' voice: { type: "string" },'
    ' note: { type: "string", env: { allowed: true } } } } }';

/// The host-injected value of the document's `${VOICE_FALLBACK}`
/// placeholder. The engine RESOLVES a placeholder
/// for the effective view and never rewrites it in the
/// source, so supplying a value is what lets a load pass
/// validation while the preservation pin still asserts the
/// placeholder is verbatim in the stored text.
const String voiceFallback = 'amy';

/// The seed text a first run offers.
const String seed = '{ volume: 1, voice: "bo" }';

/// The `set /volume 9` edit the pipelines apply.
const AisetOperation raiseVolume =
    AisetOperation(kind: AisetOperationKind.set, path: '/volume', valueText: '9');

/// The fully permitted local principal every case runs as.
Principal demo() => Principal.demo();

void main() {
  group('the full pipeline over a vault, on memory', () {
    test('VST-E2E-MEM-01 bootstrap → edit → validate → apply → reread recovers '
        'the plaintext exactly, and the inner store physically holds envelope '
        'text with no plaintext substring', () async {
      final host = CountingKeyHost();
      final inner = AisetMemoryStorage(absent: true);
      final vault = AisetVaultStorage(
        inner: inner,
        codec: vaultTestCodec(),
        key: host.request,
      );
      expect(vault.capabilities.conditionalWrite, isTrue,
          reason: 'memory can conditionally write, so the pipeline gate is open '
              'and the edit really reaches storage');

      final result = await AisetBootstrap(
        source: AisetBootstrapSourceMemory(vault),
        documentId: doc,
        principal: demo(),
        descriptorSource: descriptor,
        seedText: seed,
      ).run();
      expect(result.outcome.label, 'seeded', reason: result.summary);
      final session = result.session!;
      expect(session.snapshot.sourceText, seed);
      expect(session.snapshot.loadedFrom, 'vault_memory',
          reason: 'the snapshot carries the composed token verbatim, which is what '
              'DECISION(loaded-from-precise-token) requires of a decorator');

      final applied = await session.service.applyOperations(
        doc,
        const [raiseVolume],
        expected: session.snapshot.revisionPair,
        principal: demo(),
      );
      expect(applied.stored, isTrue, reason: applied.failure?.code);
      final candidate = applied.candidateText!;
      expect(candidate, contains('9'));

      final reread = await session.reread();
      expect(reread.sourceText, candidate,
          reason: 'the plaintext the engine wrote is the plaintext the engine reads '
              'back, byte for byte');
      expect(reread.loadedFrom, 'vault_memory');
      expect(reread.sourceRevision, applied.revision,
          reason: 'contract 1 through the whole pipeline: the commit token is the '
              'token the next read reports');

      // What the store physically holds: envelope text, and not
      // one substring of the document inside it.
      final stored = inner.text!;
      expect(stored, isNot(contains('voice')),
          reason: 'even a field name is plaintext, and an envelope payload is '
              'base64 of ciphertext');
      expect(stored, isNot(contains('"bo"')));
      expect(stored, startsWith('{"format":"$aisetVaultFormatId"'));
      expect(stored, contains('"aes-256-gcm"'));
      expect(await vaultTestCodec().decode(stored, key: host.request), reread.sourceText,
          reason: 'the stored bytes ARE the envelope of the document, and they hold '
              'nothing else');
    });

    test('VST-E2E-MEM-02 an absent vault document is ABSENT to the bootstrap, '
        'which seeds it — and a vault read never invents an empty plaintext',
        () async {
      final host = CountingKeyHost();
      final inner = AisetMemoryStorage(absent: true);
      final vault = AisetVaultStorage(
        inner: inner,
        codec: vaultTestCodec(),
        key: host.request,
      );
      final before = await captureAisetFailure(() => vault.read());
      expect(before.code, AisetErrorCode.notFound);
      expect(host.calls, 0, reason: 'absence is a question for the store');

      final result = await AisetBootstrap(
        source: AisetBootstrapSourceMemory(vault),
        documentId: doc,
        principal: demo(),
        descriptorSource: descriptor,
        seedText: seed,
      ).run();
      expect(result.outcome.label, 'seeded', reason: result.summary);
      expect(inner.isAbsent, isFalse, reason: 'the create went through the decorator');
      expect(inner.text, isNot(contains('voice')), reason: 'and it went as an envelope');
      final read = await vault.read();
      expect(read.sourceText, seed);
      expect(read.loadedFrom, 'vault_memory');
    });

    test('VST-E2E-MEM-03 source preservation through the pipeline: an edit keeps '
        'the document\'s comment, placeholder syntax, unicode and exact integer '
        'spelling', () async {
      final host = CountingKeyHost();
      final inner = AisetMemoryStorage(absent: true);
      final vault = AisetVaultStorage(
        inner: inner,
        codec: vaultTestCodec(),
        key: host.request,
      );
      // A document carrying every preservation-relevant feature,
      // seeded through the decorator and then edited through the
      // pipeline. The edit lands on `/volume`; every
      // OTHER byte of this text is expected to come back
      // unchanged, which is what `sourcePreservation: true`
      // claims of this adapter.
      const source = '{\n'
          '  // the comment the engine must keep\n'
          '  volume: 3,\n'
          '  gain: 00016,\n'
          '  voice: "настройки \${VOICE_IS_LITERAL_IN_A_STRING}",\n'
          '  note: \${VOICE_FALLBACK},\n'
          '}';
      expect((await vault.createIfAbsent(source)).status, AisetCommitStatus.committed);
      expect((await vault.read()).sourceText, source);

      final result = await AisetBootstrap(
        source: AisetBootstrapSourceMemory(vault),
        documentId: doc,
        principal: demo(),
        descriptorSource: descriptor,
        resolver: const Resolver(environment: {'VOICE_FALLBACK': voiceFallback}),
      ).run();
      expect(result.outcome.label, 'loaded', reason: result.summary);
      expect(result.snapshot!.sourceText, source);

      final applied = await result.session!.service.applyOperations(
        doc,
        const [raiseVolume],
        expected: result.snapshot!.revisionPair,
        principal: demo(),
      );
      expect(applied.stored, isTrue, reason: applied.failure?.code);
      final after = await result.session!.reread();
      expect(after.sourceText, contains('// the comment the engine must keep'));
      expect(after.sourceText, contains('gain: 00016'),
          reason: 'exact integer spelling of an untouched field survives encrypt '
              'and decrypt');
      expect(after.sourceText, contains(r'${VOICE_IS_LITERAL_IN_A_STRING}'),
          reason: 'a dollar-brace sequence inside a quoted string is '
              'literal text per docs/grammars.md, and the decorator '
              'preserves it byte-exactly');
      expect(after.sourceText, contains(r'note: ${VOICE_FALLBACK}'),
          reason: 'the BARE placeholder form is also preserved verbatim in the '
              'source...');
      expect(after.sourceText, contains('настройки'));
      expect(after.sourceText, contains('volume: 9'), reason: 'and the edit landed');
      expect(after.effectiveAtPointer('/note'), voiceFallback,
          reason: '...and is RESOLVED in the effective view, which is exactly the '
              'source-vs-effective pair the engine defines and this '
              'adapter must not disturb');
      expect(after.effectiveAtPointer('/voice'),
          'настройки \${VOICE_IS_LITERAL_IN_A_STRING}',
          reason: 'a placeholder inside a string stays literal in the effective '
              'view too: the decorator changed nothing about either '
              'spelling');
      expect(inner.text, isNot(contains('// the comment')),
          reason: 'every preserved byte is inside the envelope');
      expect(inner.text, isNot(contains('настройки')));
    });

    test('VST-E2E-MEM-04 CAS integrity through the decorator end to end: a stale '
        'second writer conflicts and then re-reads the winner\'s plaintext',
        () async {
      final host = CountingKeyHost();
      final inner = AisetMemoryStorage(initialText: await envelopeOf(seed, host));
      final vault = AisetVaultStorage(
        inner: inner,
        codec: vaultTestCodec(),
        key: host.request,
      );
      final first = _serviceOn(vault);
      final second = _serviceOn(vault);
      final a = await first.load(doc, principal: demo());
      final b = await second.load(doc, principal: demo());
      expect(a.sourceRevision, b.sourceRevision);

      final winner = await first.applyOperations(
        doc,
        const [raiseVolume],
        expected: a.revisionPair,
        principal: demo(),
      );
      expect(winner.stored, isTrue, reason: winner.failure?.code);
      final loser = await second.applyOperations(
        doc,
        const [
          AisetOperation(kind: AisetOperationKind.set, path: '/volume', valueText: '77'),
        ],
        expected: b.revisionPair,
        principal: demo(),
      );
      expect(loser.stored, isFalse);
      expect(loser.failure?.code, AisetErrorCode.revisionConflict,
          reason: 'the conflict is the INNER adapter\'s answer about the '
              'envelope-level token, forwarded verbatim');
      final after = await second.reread(doc, principal: demo());
      expect(after.sourceRevision, winner.revision);
      expect(after.sourceText, contains('9'), reason: 'the winner\'s plaintext stands');
      expect(after.sourceText, isNot(contains('77')));
      expect(after.loadedFrom, 'vault_memory');
    });

    test('VST-E2E-MEM-05 a keychain that cannot answer reaches the host as the '
        'codec\'s own typed failure, and is never an absent or empty '
        'document', () async {
      final host = CountingKeyHost();
      final inner = AisetMemoryStorage(initialText: await envelopeOf(seed, host));
      final vault = AisetVaultStorage(
        inner: inner,
        codec: vaultTestCodec(),
        key: host.request,
      );
      final service = _serviceOn(vault);
      await service.load(doc, principal: demo());
      host.unavailable = true;

      final thrown = await captureVaultFailure(() => service.reread(doc, principal: demo()));
      expect(thrown.kind, AisetVaultFailureKind.keyUnavailable,
          reason: 'the codec\'s typed failure reaches the host through the port, '
              'unwrapped and unsoftened');
      expect(thrown.code, isNot(AisetErrorCode.notFound),
          reason: 'a locked keychain is not "no document": a '
              'bootstrap that read it as absence would seed over an encrypted '
              'file');
      expect('$thrown', isNot(contains('voice')));
    });
  });

  group('the full pipeline over a vault, on a real file', () {
    test('VST-E2E-IO-01 bootstrap → edit → apply → reread over '
        'AisetNativeFileStorage; the FILE holds only envelope text, and the '
        'provenance token is the composed `vault_file`', () async {
      final host = CountingKeyHost();
      final dir = _tempDir('io_e2e');
      final inner = _nativeFile(dir);
      final vault = AisetVaultStorage(
        inner: inner,
        codec: vaultTestCodec(),
        key: host.request,
      );
      final result = await AisetBootstrap(
        source: AisetBootstrapSourceLocal(vault),
        documentId: doc,
        principal: demo(),
        descriptorSource: descriptor,
        seedText: seed,
      ).run();
      expect(result.outcome.label, 'seeded', reason: result.summary);
      final session = result.session!;
      expect(session.snapshot.loadedFrom, 'vault_file',
          reason: 'the io adapter reports `file` — through the DEFAULT parameter, '
              'which is exactly the trap — so the composed token both '
              'names the file and says the plaintext is not what the file '
              'holds');
      expect(session.snapshot.loadedFrom, isNot('file'));

      final applied = await session.service.applyOperations(
        doc,
        const [raiseVolume],
        expected: session.snapshot.revisionPair,
        principal: demo(),
      );
      expect(applied.stored, isTrue, reason: applied.failure?.code);
      final reread = await session.reread();
      expect(reread.sourceText, applied.candidateText);
      expect(reread.sourceRevision, applied.revision);

      // What the peer physically holds.
      final file = File('${dir.path}/cfg.json5');
      final raw = file.readAsStringSync();
      expect(raw, isNot(contains('voice')), reason: 'the file holds no plaintext');
      expect(raw, isNot(contains('bo"')));
      expect(raw, startsWith('{"format":"$aisetVaultFormatId"'));
      expect(await vaultTestCodec().decode(raw, key: host.request), reread.sourceText);

      // A NEW adapter over the same durable bytes: a different process
      // in all but name.
      final reopened = AisetVaultStorage(
        inner: _nativeFile(dir),
        codec: vaultTestCodec(),
        key: host.request,
      );
      final second = await reopened.read();
      expect(second.sourceText, reread.sourceText);
      expect(second.revision, reread.sourceRevision,
          reason: 'the token is the file\'s own revision of those bytes, not '
              'something a previous instance remembered');
      expect(second.loadedFrom, 'vault_file');
    });

    test('VST-E2E-IO-02 the stored ENVELOPE is what the file quota governs, and '
        'the decorator\'s size-only refusal is what a caller sees '
        'at this boundary', () async {
      final host = CountingKeyHost();
      // One tight quota, declared once and configured on BOTH layers so
      // the case cannot pass by the two gates disagreeing:
      // the decorator answers first, in its own words.
      const quota = 2048;
      final dir = _tempDir('io_quota');
      final inner = AisetNativeFileStorage(
        '${dir.path}/cfg.json5',
        settings: const AisetNativeFileSettings(limits: Limits(maxFileSize: quota)),
      );
      final vault = AisetVaultStorage(
        inner: inner,
        codec: vaultTestCodec(),
        key: host.request,
        limits: const Limits(maxFileSize: quota),
      );
      expect((await vault.createIfAbsent(seed)).status, AisetCommitStatus.committed);
      final stored = File('${dir.path}/cfg.json5').readAsStringSync();

      final big = '{"voice": "${'z' * 4000}"}';
      final refusal = await vault.compareAndSwap(
        expectedRevision: (await vault.read()).revision,
        sourceText: big,
      );
      expect(refusal.status, AisetCommitStatus.rejected,
          reason: 'the refusal is a capacity answer, not a crash and not '
              'a silently smaller write');
      expect(refusal.detail, contains('encrypted envelope'),
          reason: 'and it says which representation was measured');
      expect(refusal.detail, isNot(contains('zzz')), reason: 'SEC-01: sizes only');
      expect(File('${dir.path}/cfg.json5').readAsStringSync(), stored,
          reason: 'a refused candidate must not damage the previous version');
      expect(stored, isNot(contains('zzz')));
    });

    test('VST-E2E-IO-03 the io adapter\'s own quota gate still binds, '
        'with the decorator\'s gate deliberately opened wider: '
        'the inner `rejected` is forwarded unchanged', () async {
      final host = CountingKeyHost();
      const ioQuota = 2048;
      final dir = _tempDir('io_quota2');
      final inner = AisetNativeFileStorage(
        '${dir.path}/cfg.json5',
        settings: const AisetNativeFileSettings(limits: Limits(maxFileSize: ioQuota)),
      );
      final vault = AisetVaultStorage(
        inner: inner,
        // The codec's gate is OFF and the vault's is wide open,
        // so the ONLY refusal left in the chain is the io
        // adapter's, measured over exactly the envelope bytes this layer
        // handed it. That is the "if the inner adapter also refuses,
        // that is fine" half of contract 3.
        codec: vaultTestCodec(),
        key: host.request,
        limits: const Limits(maxFileSize: 1 << 30),
      );
      expect((await vault.createIfAbsent(seed)).status, AisetCommitStatus.committed);
      final big = '{"voice": "${'z' * 4000}"}';
      final refusal = await vault.compareAndSwap(
        expectedRevision: (await vault.read()).revision,
        sourceText: big,
      );
      expect(refusal.status, AisetCommitStatus.rejected);
      expect(refusal.detail, contains('$ioQuota'),
          reason: 'the inner adapter\'s own limit statement travels with its '
              'status: the decorator relabels nothing');
      expect(refusal.detail, isNot(contains('zzz')));
    });

    test('VST-E2E-IO-04 CONTRACT 5 over an adapter that really declares them: '
        '`backup`, `history`, `changeNotifications`, `mode`, `persistent`, '
        '`conditionalWrite` and `crossContextConcurrency` are inherited from io '
        'while `loadLkg`, `supportsOpaque` and `validationAuthority` are this '
        'layer\'s own answers', () async {
      final dir = _tempDir('io_caps');
      final inner = _nativeFile(dir);
      final vault = AisetVaultStorage(
        inner: inner,
        codec: vaultTestCodec(),
        key: CountingKeyHost().request,
      );
      final declared = vault.capabilities;
      final innerCaps = inner.capabilities;
      expect(innerCaps.backup, isTrue, reason: 'the io adapter keeps a .back chain');
      expect(innerCaps.loadLkg, isTrue, reason: 'and offers last-known-good recovery');
      expect(innerCaps.supportsOpaque, isTrue, reason: 'and implements the byte port');
      expect(declared.backup, isTrue,
          reason: 'inherited truthfully: the chain rotates ENVELOPES, so the rotated '
              'slots really are there for a host to find');
      expect(declared.history, innerCaps.history);
      expect(declared.changeNotifications, innerCaps.changeNotifications);
      expect(declared.mode, innerCaps.mode);
      expect(declared.persistent, innerCaps.persistent);
      expect(declared.crossContextConcurrency, innerCaps.crossContextConcurrency);
      expect(declared.conditionalWrite, innerCaps.conditionalWrite);
      expect(declared.loadLkg, isFalse, reason: 'withheld by this layer, by design');
      expect(declared.supportsOpaque, isFalse, reason: 'this class implements no byte port');
      expect(declared.validationAuthority, ValidationAuthority.none);
      expect(declared.sourcePreservation, isTrue);
      expect(declared.note, contains(innerCaps.note),
          reason: 'the io note carries the durability sentence and the '
              'one-adapter-per-document warning, and both stay true');
    });

    test('VST-E2E-IO-05 the two withheld flags are LIVE pipeline gates over the '
        'very adapter that would have answered both', () async {
      final host = CountingKeyHost();
      final dir = _tempDir('io_gates');
      final inner = _nativeFile(dir);
      final vault = AisetVaultStorage(
        inner: inner,
        codec: vaultTestCodec(),
        key: host.request,
      );
      // One commit, then a session boundary, then a second commit:
      // io rotates exactly one slot per editing session, so this leaves a
      // real backup slot holding a real envelope.
      expect((await vault.createIfAbsent(seed)).status, AisetCommitStatus.committed);
      inner.beginEditingSession();
      final read = await vault.read();
      expect(
        (await vault.compareAndSwap(
          expectedRevision: read.revision,
          sourceText: '{"volume": 42, "voice": "amy"}',
        ))
            .status,
        AisetCommitStatus.committed,
      );

      // The fixture state, proven first: the inner
      // adapter offers both surfaces and its chain holds a
      // decryptable envelope.
      expect(inner.capabilities.loadLkg, isTrue);
      final direct = await inner.loadLkg();
      expect(direct.loadedFrom, 'lkg');
      expect(await vaultTestCodec().decode(direct.sourceText, key: host.request), seed);
      expect((await inner.readBytes()).bytes, isNotEmpty);

      // GATE 1 — LKG. The host wires the io chain as the seam, so
      // the ONLY thing between the pipeline and an auto-restore of an
      // older encrypted revision is the decorator's declaration.
      final lkgService = AisetService()
        ..register(AisetDocumentRegistration(
          documentId: doc,
          storage: vault,
          descriptorSource: descriptor,
          lastKnownGood: inner.loadLkg,
        ));
      await lkgService.load(doc, principal: demo());
      final lkg = await lkgService.loadLkg(doc, principal: demo());
      expect(lkg.outcome, AisetLoadLkgOutcome.unavailable,
          reason: 'a withheld capability is refused at the gate rather '
              'than attempted and explained afterwards');
      expect(lkg.isRecovered, isFalse);
      expect(lkg.detail, contains('load_lkg'));
      expect(inner.backupChain(), isNotEmpty,
          reason: 'withheld means NOT CONSULTED, not broken: the host can still '
              'reach its own chain through the adapter it owns');

      // GATE 2 — the opaque byte port. Registering the vault
      // document opaque must be refused, never quietly served by the
      // text port (A-P6).
      final opaqueService = AisetService()
        ..register(AisetDocumentRegistration(
          documentId: doc,
          storage: vault,
          descriptorSource: descriptor,
          opaque: true,
        ));
      final failure =
          await captureAisetFailure(() => opaqueService.readOpaque(doc, principal: demo()));
      expect(failure.code, AisetErrorCode.unsupportedCapability);
      expect(failure.detail, contains('supportsOpaque'),
          reason: 'the refusal names the declaration that produced it, so a host is '
              'not left guessing which layer said no');
    });
  });

  group('the decorator over the shipped remote document_api profile', () {
    test('VST-E2E-RMT-01 a remote ETag the profile cannot reconcile with the body '
        'stays the PROFILE\'S failure, forwarded unchanged and never '
        'turned into absence or into a locally computed revision',
        () async {
      final host = CountingKeyHost();
      final envelope = await envelopeOf(vaultedDocument, foreignKeyHost());
      final transport = AisetFakeTransport()
        ..reply(
          'GET',
          '/api/document',
          // A body that IS a valid envelope, served under an
          // ETag that contradicts it: the broken-proxy case the profile
          // exists to catch.
          RemoteResponse.http(
            200,
            bodyBytes: utf8.encode(envelope),
            headers: {'etag': '"proxy-rewrote-me"'},
          ),
        );
      final remote = AisetRemoteDocumentApiStorage(
        AisetRemoteConfig(transport: transport, base: '/api', documentId: doc),
      );
      final vault = AisetVaultStorage(
        inner: remote,
        codec: vaultTestCodec(),
        key: host.request,
      );

      final failure = await captureAisetFailure(() => vault.read());
      expect(failure.code, AisetErrorCode.storageError,
          reason: 'the profile\'s own verdict, propagated unchanged');
      expect(failure.code, isNot(AisetErrorCode.notFound),
          reason: 'a mismatched token is not "no document": a bootstrap that '
              'read it as absence would seed over a real remote body');
      expect(failure.message, contains('ETag'),
          reason: 'the profile\'s words reach the host, so the caller can tell a '
              'proxy from a missing file');
      expect(host.calls, 0,
          reason: 'the inner profile threw before this layer had '
              'anything to decrypt, so the keychain was never woken and no '
              'revision of our own was ever produced');
    });

    test('VST-E2E-RMT-02 an honest server whose conditional save cannot be '
        'confirmed yields `uncertain` through the decorator, and the '
        'write is NOT repeated', () async {
      final host = CountingKeyHost();
      final server = _DocApiServer();
      final transport = AisetFakeTransport();
      server.wire(transport);
      final remote = AisetRemoteDocumentApiStorage(
        AisetRemoteConfig(transport: transport, base: '/api', documentId: doc),
      );
      final vault = AisetVaultStorage(
        inner: remote,
        codec: vaultTestCodec(),
        key: host.request,
      );

      final created = await vault.createIfAbsent(vaultedDocument);
      expect(created.status, AisetCommitStatus.committed);
      expect(created.revision, server.revisionNow,
          reason: 'the token is the inner profile\'s own, verbatim');
      final read = await vault.read();
      expect(read.sourceText, vaultedDocument);
      expect(read.loadedFrom, 'vault_remote');

      // The server now answers a conditional save 200 with NO
      // usable ETag: the profile's own documented route to
      // `uncertain` (a 2xx whose token cannot be established), reached
      // through real wire behaviour rather than a scripted answer.
      server.withholdEtag = true;
      final result = await vault.compareAndSwap(
        expectedRevision: read.revision,
        sourceText: vaultedDocumentB,
      );
      expect(result.status, AisetCommitStatus.uncertain,
          reason: 'a decorator that upgraded an uncertain landing to a '
              'commit, or downgraded it to a conflict, would be where a document '
              'gets written twice');
      expect(result.isCommitted, isFalse);
      expect(server.puts, 2,
          reason: 'one accepted create plus ONE conditional save: the uncertain '
              'answer was not repeated, which is the port\'s rule '
              '(re-read, never repeat)');
      expect(result.detail, contains('re-read'),
          reason: 'the profile\'s recovery instruction travels with the status');
    });

    test('VST-E2E-RMT-03 an unreachable remote is a storage error propagated '
        'unchanged, and the bootstrap never seeds over it (STO-05)', () async {
      final host = CountingKeyHost();
      final transport = AisetFakeTransport()
        ..failTransport('GET', '/api/document', 'connection-failed');
      final vault = AisetVaultStorage(
        inner: AisetRemoteDocumentApiStorage(
          AisetRemoteConfig(transport: transport, base: '/api', documentId: doc),
        ),
        codec: vaultTestCodec(),
        key: host.request,
      );
      final failure = await captureAisetFailure(() => vault.read());
      expect(failure.code, AisetErrorCode.storageError);
      expect(failure.code, isNot(AisetErrorCode.notFound));
      expect(host.calls, 0, reason: 'the failure is the store\'s, so the keychain is '
          'never consulted');

      final result = await AisetBootstrap(
        source: AisetBootstrapSourceRemoteApi(
          AisetRemoteDocumentApiStorage(
            AisetRemoteConfig(transport: transport, base: '/api', documentId: doc),
          ),
          profile: AisetRemoteProfile.documentApi,
        ),
        documentId: doc,
        principal: demo(),
        descriptorSource: descriptor,
        seedText: seed,
      ).run();
      expect(result.outcome.label, 'failed', reason: result.summary);
      expect(result.readOutcome?.label, 'unavailable');
      expect(transport.requests.where((RemoteRequest r) => r.method == 'PUT'), isEmpty,
          reason: 'and no seed was written over a document that was merely '
              'unreachable');
    });
  });

  group('what the decorator is NOT (contract 4, over the real file)', () {
    test('VST-E2E-COR-01 a file the codec cannot interpret is a shape failure at '
        'the port and is never `NOT_FOUND`: a bootstrap must not seed over '
        'it', () async {
      final dir = _tempDir('io_corrupt');
      final file = File('${dir.path}/cfg.json5')
        ..writeAsStringSync('{ format: "aiset_vault_v1", kdf: 1, cipher: 2 }');
      final host = CountingKeyHost();
      final vault = AisetVaultStorage(
        inner: _nativeFile(dir),
        codec: vaultTestCodec(),
        key: host.request,
      );
      final failure = await expectVaultFailureAsync(() => vault.read());
      expect(failure.kind, AisetVaultFailureKind.envelopeShape);
      expect(failure.code, isNot(AisetErrorCode.notFound));
      expect(host.calls, 0, reason: 'the shape check precedes the keychain');

      final result = await AisetBootstrap(
        source: AisetBootstrapSourceLocal(vault),
        documentId: doc,
        principal: demo(),
        descriptorSource: descriptor,
        seedText: seed,
      ).run();
      expect(result.readOutcome?.label, anyOf('invalid', 'unavailable'),
          reason: 'the pipeline classifies a non-NOT_FOUND read failure as '
              'present-but-broken, never as absence');
      expect(file.readAsStringSync(), '{ format: "aiset_vault_v1", kdf: 1, cipher: 2 }',
          reason: 'and no seed was written over a document that merely '
              'will not open');
    });

    test('VST-E2E-COR-02 a file holding an envelope sealed under a '
        'different key is an integrity failure and is never absence either',
        () async {
      final envelope = await envelopeOf(seed, foreignKeyHost());
      final dir = _tempDir('io_wrongkey');
      File('${dir.path}/cfg.json5').writeAsStringSync(envelope);
      final vault = AisetVaultStorage(
        inner: _nativeFile(dir),
        codec: vaultTestCodec(),
        key: CountingKeyHost().request,
      );
      final failure = await expectVaultFailureAsync(() => vault.read());
      expect(failure.kind, AisetVaultFailureKind.integrity);
      expect(failure.code, isNot(AisetErrorCode.notFound));
      expect(File('${dir.path}/cfg.json5').readAsStringSync(), envelope,
          reason: 'the failed read stored nothing and repaired nothing');
    });
  });
}

// -- fixtures ---------------------------------------------------------------

/// A temp directory, removed with the test.
Directory _tempDir(String tag) {
  final dir = Directory.systemTemp.createTempSync('aiset_vault_$tag');
  addTearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });
  return dir;
}

/// A native-file adapter for `cfg.json5` inside [dir], with the
/// shipped defaults (backup depth 5, real `fsync`).
AisetNativeFileStorage _nativeFile(Directory dir) =>
    AisetNativeFileStorage('${dir.path}/cfg.json5');

/// [doc] registered in a fresh service over [storage].
AisetService _serviceOn(AisetStorage storage) => AisetService()
  ..register(AisetDocumentRegistration(
    documentId: doc,
    storage: storage,
    descriptorSource: descriptor,
  ));

/// A stateful `document_api` server routed into an
/// [AisetFakeTransport], obeying the wire contract the shipped profile
/// enforces: the token it serves in an `ETag` IS the
/// `sha256:` revision of the bytes it serves, because the
/// profile cross-checks the two and fails a read whose body and
/// token disagree.
///
/// [withholdEtag] is the one deviation it can offer, and the
/// deviation the profile's own code documents: a 2xx
/// conditional save that carries no usable `ETag`. That is the
/// profile's own route to `AisetCommitStatus.uncertain`
/// (`document_profile_storage.dart:385-405`), reached here through real
/// wire behaviour rather than a scripted result object — which
/// is what makes the decorator's forwarding of `uncertain`
/// a claim about the shipped stack.
final class _DocApiServer {
  /// A server with no stored document: the absent state a
  /// create-if-absent needs.
  _DocApiServer();

  /// The stored body, or `null` while the resource is absent.
  List<int>? bytes;

  /// When true, a successful conditional save answers 200 with
  /// NO `ETag` header.
  bool withholdEtag = false;

  /// The number of conditional saves this server accepted.
  int puts = 0;

  /// The token this server currently calls its stored body.
  String? get revisionNow => bytes == null ? null : sourceRevisionOfBytes(bytes!);

  /// Routes `GET`/`PUT` on `/api/document` into [fake].
  void wire(AisetFakeTransport fake) {
    fake.route('GET', '/api/document', (_) => _get());
    fake.route('PUT', '/api/document', _put);
  }

  RemoteResponse _get() {
    final held = bytes;
    if (held == null) {
      return RemoteResponse.http(404, bodyText: '{"ok": false, "error": {'
          '"code": "NOT_FOUND", "message": "The document is not stored"}}');
    }
    return RemoteResponse.http(
      200,
      bodyBytes: held,
      headers: {'etag': '"${sourceRevisionOfBytes(held)}"'},
    );
  }

  RemoteResponse _put(RemoteRequest request) {
    final sent = request.bodyBytes;
    if (sent == null) {
      return RemoteResponse.http(400, bodyText: '{"ok": false}');
    }
    final condition = request.headers['If-None-Match'];
    final expected = request.headers['If-Match'];
    if (condition == '*') {
      if (bytes != null) {
        return RemoteResponse.http(412, bodyText: '{"ok": false}');
      }
      bytes = sent;
      puts++;
      return _stored();
    }
    if (expected != null) {
      if (bytes == null) {
        return RemoteResponse.http(404, bodyText: '{"ok": false}');
      }
      if (expected.replaceAll('"', '') != revisionNow) {
        return RemoteResponse.http(412, bodyText: '{"ok": false}');
      }
      bytes = sent;
      puts++;
      return _stored();
    }
    return RemoteResponse.http(428, bodyText: '{"ok": false}');
  }

  RemoteResponse _stored() => RemoteResponse.http(
        200,
        // A realistic conditional-save answer: a small status body
        // that is NOT the document, and the new token in the headers.
        bodyText: '{"ok": true}',
        headers: withholdEtag ? const <String, String>{} : {'etag': '"$revisionNow"'},
      );
}
