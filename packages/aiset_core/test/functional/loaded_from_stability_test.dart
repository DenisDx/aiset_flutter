/// Finding LOADED-FROM-LABEL-DRIFT (T-92 visual QA): the snapshot's
/// `loadedFrom` must be the adapter's PRECISE load token and must stay
/// STABLE for a given backend across the boot read, a write's
/// post-commit rebuild, an adopted re-read and a later reload
/// (`AisetSnapshot.loadedFrom`, DECISION(loaded-from-precise-token)).
///
/// The defect this pins: after a committed write the pipeline rebuilt the
/// state with `loadedFrom: storage.capabilities.mode.label`, i.e.
/// the COARSE storage category (`local` for every persistent local
/// adapter), while a plain read reports the adapter's own token
/// (`web_local_storage`, `web_indexed_db`, `file`, …). The web demo
/// therefore showed `web_local_storage` on boot and `local` after the first
/// Apply even though both states came from the SAME adapter.
///
/// Both cases run through the real commit pipeline (recheck read, CAS,
/// post-commit `buildSnapshot`) and assert the SAME token on:
/// the boot snapshot, the cached post-commit state (what a `load`
/// answers without re-reading), and a fresh `reread`. The scripted case
/// uses a distinct coarse-vs-precise pair, so it FAILS on
/// the pre-fix implementation (it returned `'local'`);
/// the `AisetMemoryStorage` case uses the core's real adapter and shows the
/// rule holds where the two spellings coincide.
///
/// Hermetic: no Python, no `AISET_PYTHON_BASELINE`, no browser.
library;

import 'package:aiset_core/aiset_core.dart';
import 'package:test/test.dart';

import '../test_utils/bootstrap_fixtures.dart';

/// The document id every case registers under.
const String stableDocument = 'cfg';

/// `set /volume 9`, the one-operation batch both cases submit.
const AisetOperation raiseVolume =
    AisetOperation(kind: AisetOperationKind.set, path: '/volume', valueText: '9');

/// The capability shape of a persistent LOCAL adapter that can
/// conditionally write — the `local` half of the vocabulary
/// `AisetStorageCapabilities.webLocalStorage` declares, with the CAS the
/// test pipeline needs so the commit is not refused. The MODE label is
/// `local`; the adapter's read token below is the precise
/// `web_local_storage`, and that difference is the whole point.
const AisetStorageCapabilities kPersistentLocalCaps = AisetStorageCapabilities(
  mode: StorageMode.local,
  persistent: true,
  conditionalWrite: true,
  crossContextConcurrency: false,
  sourcePreservation: true,
  backup: false,
  history: false,
  loadLkg: false,
  changeNotifications: false,
  note: 'scripted local store: precise token differs from the mode label',
);

/// A read answer carrying the adapter's PRECISE token, the way
/// `aiset_storage_web` shapes it.
AisetStoredDocument presentWithToken(String text, String revision, String token) =>
    AisetStoredDocument(sourceText: text, revision: revision, loadedFrom: token);

/// A service over [store] with [stableDocument] registered.
AisetService wiredService(AisetStorage store) => AisetService()
  ..register(AisetDocumentRegistration(
    documentId: stableDocument,
    storage: store,
    descriptorSource: kBootstrapDescriptor,
  ));

void main() {
  group('the loadedFrom token is stable across the write and reload paths', () {
    test('a persistent local adapter keeping its precise token survives a '
        'committed write: boot, post-commit cache and reread '
        'all answer it, never the coarse mode label', () async {
      const preciseToken = 'web_local_storage';
      final store = ScriptedStableStorage(
        readAnswer: () => presentWithToken(kValidDocument, 'probe:pre', preciseToken),
        writeResult:
            const AisetCommitResult(AisetCommitStatus.committed, revision: 'probe:post'),
      );
      final service = wiredService(store);

      final boot = await service.load(stableDocument, principal: Principal.demo());
      expect(boot.loadedFrom, preciseToken,
          reason: 'the boot read reports the adapter\'s own token');

      final result = await service.applyOperations(
        stableDocument,
        const [raiseVolume],
        expected: boot.revisionPair,
        principal: Principal.demo(),
      );
      expect(result.stored, isTrue, reason: '${result.failure}');

      // The cached post-commit state — served by `load` WITHOUT a fresh
      // read, so what it says can only come from the commit-path
      // `buildSnapshot`. This is the exact site of the drift.
      final afterWrite = await service.load(stableDocument, principal: Principal.demo());
      expect(afterWrite.loadedFrom, preciseToken,
          reason: 'the just-committed bytes come from the same adapter as the '
              'boot read, so the provenance token must not change');
      expect(afterWrite.loadedFrom, isNot(kPersistentLocalCaps.mode.label),
          reason: 'the coarse storage category is not a per-load provenance');

      // And the reload path, on its own fresh read.
      final reloaded = await service.reread(stableDocument, principal: Principal.demo());
      expect(reloaded.loadedFrom, preciseToken);
    });

    test('the real memory adapter answers the same token on boot, after a '
        'committed write and after a reload', () async {
      final store = AisetMemoryStorage(initialText: kValidDocument);
      final service = wiredService(store);

      final boot = await service.load(stableDocument, principal: Principal.demo());
      expect(boot.loadedFrom, 'memory');

      final result = await service.applyOperations(
        stableDocument,
        const [raiseVolume],
        expected: boot.revisionPair,
        principal: Principal.demo(),
      );
      expect(result.stored, isTrue, reason: '${result.failure}');

      final afterWrite = await service.load(stableDocument, principal: Principal.demo());
      expect(afterWrite.loadedFrom, boot.loadedFrom,
          reason: 'the token the fix preserves is the adapter\'s, and the '
              'reload must agree with the boot read');
      final reloaded = await service.reread(stableDocument, principal: Principal.demo());
      expect(reloaded.loadedFrom, boot.loadedFrom);
    });

    test('the adopted re-read of an uncertain commit keeps the precise token too',
        () async {
      // The `_adoptRead` path already travelled `stored.loadedFrom`;
      // pinned beside the fixed commit path so the two build sites
      // cannot drift apart again.
      const preciseToken = 'web_indexed_db';
      final store = ScriptedStableStorage(
        readAnswer: () => presentWithToken(kValidDocument, 'probe:pre', preciseToken),
        writeResult: const AisetCommitResult(AisetCommitStatus.uncertain,
            detail: 'the adapter lost the response'),
      );
      final service = wiredService(store);

      final boot = await service.load(stableDocument, principal: Principal.demo());
      final result = await service.applyOperations(
        stableDocument,
        const [raiseVolume],
        expected: boot.revisionPair,
        principal: Principal.demo(),
      );
      expect(result.stored, isFalse, reason: 'an uncertainty is never a save');

      final afterRefusal = await service.load(stableDocument, principal: Principal.demo());
      expect(afterRefusal.loadedFrom, preciseToken);
    });
  });
}

/// The minimal recording store the stability cases need: [readAnswer] answers
/// every `read()`, and a conditional write answers [writeResult].
final class ScriptedStableStorage implements AisetStorage {
  ScriptedStableStorage({required this.readAnswer, required this.writeResult});

  /// The scripted answer of `read()`.
  final AisetStoredDocument Function() readAnswer;

  /// The scripted answer of `compareAndSwap`.
  final AisetCommitResult writeResult;

  /// How many conditional writes the run submitted.
  int writes = 0;

  @override
  AisetStorageCapabilities get capabilities => kPersistentLocalCaps;

  @override
  Future<AisetStoredDocument> read() async => readAnswer();

  @override
  Future<AisetCommitResult> compareAndSwap({
    required String expectedRevision,
    required String sourceText,
  }) async {
    writes++;
    return writeResult;
  }

  @override
  Future<AisetCommitResult> createIfAbsent(String sourceText) async =>
      throw AisetFailure(AisetErrorCode.storageError, 'the scenario never creates');
}
