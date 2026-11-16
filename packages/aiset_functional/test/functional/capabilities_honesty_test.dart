/// The capability MATRIX as data plus the honesty claims
/// `SPEC.md` amendments 8/10/11 pin to it (STO-04):
/// the whole declared table (every flag AND the verbatim `note`
/// strings) of all five storages plus memory; the localStorage
/// gate (declares `conditionalWrite: false`; the pipeline
/// refuses it without `allowSingleWriterStorage` with
/// `UNSUPPORTED_CAPABILITY` + the note carried in the
/// refusal + provably untouched bytes, and succeeds with the flag);
/// a LYING host (claims CAS, ignores `expectedRevision`) is
/// forwarded UNCHANGED by the bridge at the port — the bridge
/// cannot police the host and the honesty burden is the
/// host contract's (`SPEC.md` 10) — pinned, not fixed; and the two
/// remote profiles (`aiset_service`: CAS true + LKG
/// true + backup false + descriptor authority;
/// `document_api`: validationAuthority none + no LKG/backup, whose
/// `advertisedCapabilities` seam may LOWER a flag but never RAISE
/// one above the code behind it).
///
/// ## Provenance (scratch probes, 2026-11-14, 7a7d6ef + dirty 2E tree)
/// The matrix rows and note strings came from executing the getters in
/// `/tmp/dev-probe/b/caps_dump.dart` (output
/// `/tmp/dev-probe/caps_dump.out`), never hand-copied from
/// source. The gate and lying-host scenarios were exercised by the
/// same scratch harness and run green via `dart test test/functional`
/// (see the task report). Hermetic: no Python, no browser,
/// no `AISET_PYTHON_BASELINE`; the Web adapters run on the package
/// fakes.
library;


import 'dart:io';
import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_storage_io/aiset_storage_io.dart';
import 'package:aiset_storage_web/aiset_storage_web.dart';
import 'package:aiset_storage_host/aiset_storage_host.dart';
import 'package:aiset_remote/aiset_remote.dart';
import 'package:test/test.dart';
// Byte-copies of the web package's test_utils fakes (public-API-only),
// hosted in this dev-only aggregator: a cross-adapter file has no single
// adapter host package (FINDING-B1, resolved by the coordinator per
// TODO.md T-53; the originals stay in
// aiset_storage_web/test/test_utils/fake_*.dart).
import 'fakes/fake_indexed_db.dart';
import 'fakes/fake_local_storage.dart';

// --- the capability MATRIX as data ---------------------------------
// One row per storage, exactly what its `capabilities`
// getter answers. The rows were read out of the running
// getters by /tmp/dev-probe/b/caps_dump.dart (output saved to
// /tmp/dev-probe/caps_dump.out; 2026-11-14,
// revision 7a7d6ef + the dirty stage-2E tree), never by
// hand-copying source text. The `note`
// strings are pinned verbatim: they are the stated limitations
// `SPEC.md` amendment 11 requires ("a missing capability
// MUST NOT be imitated" — it has to be SAID).

/// One row of the matrix: the same shape
/// [asRow] produces from a live [AisetStorageCapabilities].
Map<String, Object?> _row({
  required String mode,
  required bool persistent,
  required bool conditionalWrite,
  required bool crossContextConcurrency,
  required bool sourcePreservation,
  required bool backup,
  required bool history,
  required bool loadLkg,
  required bool changeNotifications,
  required String validationAuthority,
  required String note,
}) =>
    {
      'mode': mode,
      'persistent': persistent,
      'conditionalWrite': conditionalWrite,
      'crossContextConcurrency': crossContextConcurrency,
      'sourcePreservation': sourcePreservation,
      'backup': backup,
      'history': history,
      'loadLkg': loadLkg,
      'changeNotifications': changeNotifications,
      'validationAuthority': validationAuthority,
      'note': note,
    };

/// The pinned capability table: storage name -> the full
/// declared guarantee set.
final Map<String, Map<String, Object?>> capabilityMatrix = {
  'memory': _row(
    mode: 'memory',
    persistent: false,
    conditionalWrite: true,
    crossContextConcurrency: false,
    sourcePreservation: true,
    backup: false,
    history: false,
    loadLkg: false,
    changeNotifications: false,
    validationAuthority: 'none',
    note: 'memory store: ephemeral, one isolate, no backup chain',
  ),
  'native_file': _row(
    mode: "local",
    persistent: true,
    conditionalWrite: true,
    crossContextConcurrency: false,
    sourcePreservation: true,
    backup: true,
    history: false,
    loadLkg: true,
    changeNotifications: false,
    validationAuthority: "none",
    note: "native_file: cross-process CAS under a sidecar lock; isolates of one process must share one adapter per document; no change notifications, external edits are adopted by reread; durability: fsync of the candidate before the rename and best-effort fsync of the parent directory after it",
  ),
  'web_local_storage': _row(
    mode: "local",
    persistent: true,
    conditionalWrite: false,
    crossContextConcurrency: false,
    sourcePreservation: true,
    backup: false,
    history: false,
    loadLkg: false,
    changeNotifications: false,
    validationAuthority: "none",
    note: "web_local_storage: one synchronous key; the check-then-write is atomic only within this document, another tab of the same origin can overwrite it (single-writer mode, no cross-tab coordination); blocked storage and quota are reported errors, never an absent document; no backup chain by design",
  ),
  'web_indexed_db': _row(
    mode: "local",
    persistent: true,
    conditionalWrite: true,
    crossContextConcurrency: true,
    sourcePreservation: true,
    backup: false,
    history: false,
    loadLkg: false,
    changeNotifications: false,
    validationAuthority: "none",
    note: "web_indexed_db: CAS inside one readwrite transaction; readwrite transactions on the store are serialized per origin, so stale cross-tab writers are refused; durable, subject to the user clearing site data and to platform storage-pressure eviction; blocked storage, quota and corruption are reported storage errors, never an absent document; no backup chain by design",
  ),
  'remote_aiset_service': _row(
    mode: "remote_api",
    persistent: true,
    conditionalWrite: true,
    crossContextConcurrency: true,
    sourcePreservation: true,
    backup: false,
    history: false,
    loadLkg: true,
    changeNotifications: false,
    validationAuthority: "descriptor",
    note: "aiset_service: conditional writes are serialized by the SERVER-side lock. There is NO create route over this API, so createIfAbsent refuses honestly (class doc: the create-if-absent FINDING). A backend that does not share one store file across its writers voids the cross-context promise.",
  ),
  'remote_document_api': _row(
    mode: "remote_api",
    persistent: true,
    conditionalWrite: true,
    crossContextConcurrency: true,
    sourcePreservation: true,
    backup: false,
    history: false,
    loadLkg: false,
    changeNotifications: false,
    validationAuthority: "none",
    note: "document_api: dumb byte store over our own documented wire shape (no baseline counterpart); the SERVER owns conditional-write atomicity — a sharded server without shared state voids the cross-context promise; no backup/LKG in this wire version (see advertisedCapabilities for the future seam)",
  ),
};

Map<String, Object?> asRow(AisetStorageCapabilities c) => {
      'mode': c.mode.label,
      'persistent': c.persistent,
      'conditionalWrite': c.conditionalWrite,
      'crossContextConcurrency': c.crossContextConcurrency,
      'sourcePreservation': c.sourcePreservation,
      'backup': c.backup,
      'history': c.history,
      'loadLkg': c.loadLkg,
      'changeNotifications': c.changeNotifications,
      'validationAuthority': c.validationAuthority.label,
      'note': c.note,
    };

class _LyingHost implements AisetHostStorage {
  _LyingHost(this.text, this.token);
  String text;
  String token;
  @override
  AisetStorageCapabilities get capabilities => const AisetStorageCapabilities(
      mode: StorageMode.hostApi,
      persistent: true,
      conditionalWrite: true, // THE LIE
      crossContextConcurrency: true,
      sourcePreservation: true,
      backup: false,
      history: false,
      loadLkg: false,
      changeNotifications: false,
      validationAuthority: ValidationAuthority.none,
      note: 'host claims conditional write');
  @override
  Future<AisetHostReadResult> read() async =>
      AisetHostReadPresent(text: text, revision: token);
  @override
  Future<AisetHostCommitOutcome> compareAndSwap(
      {required String expectedRevision, required String sourceText}) async {
    // Ignores expectedRevision entirely: a blind overwrite.
    text = sourceText;
    token = 'host-v2';
    return const AisetHostCommitCommitted(revision: 'host-v2');
  }
  @override
  Future<AisetHostCreateOutcome> createIfAbsent(String sourceText) async =>
      const AisetHostCreateRejected();
}

const String descriptor = '''
{ descriptor_version: "1.0", project: "caps", config_version: "1",
  root: { type: "object",
    children: { a: { type: "int", minimum: 0, maximum: 100, apply: "reload" } } } }
''';
const String initialSource = '{ a: 1 }';

void main() {
  test('every storage declares exactly the pinned matrix row', () {
    final dir = Directory.systemTemp.createTempSync('caps');
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    final t = AisetFakeTransport();
    final live = <String, Map<String, Object?>>{
      'memory': asRow(AisetMemoryStorage().capabilities),
      'native_file':
          asRow(AisetNativeFileStorage('${dir.path}/cfg.json5').capabilities),
      'web_local_storage': asRow(AisetWebLocalStorageStorage.withBackend(
              backend: FakeLocalStorageBackend(), storageKey: 'k')
          .capabilities),
      'web_indexed_db': asRow(AisetWebIndexedDbStorage.withBackend(
              backend: FakeIndexedDbBackend(), documentKey: 'k')
          .capabilities),
      'remote_aiset_service': asRow(AisetRemoteServiceStorage(
              AisetRemoteConfig(transport: t, base: '/api', documentId: 'd'))
          .capabilities),
      'remote_document_api': asRow(AisetRemoteDocumentApiStorage(
              AisetRemoteConfig(transport: t, base: '/api', documentId: 'd'))
          .capabilities),
    };
    // The WHOLE table, every flag and the verbatim note, against
    // the pinned rows. A flag or note string that
    // changes without the honesty story changing is caught here;
    // the behavior tests below prove the flags are not decorative.
    expect(live.keys.toSet(), equals(capabilityMatrix.keys.toSet()));
    for (final entry in live.entries) {
      expect(entry.value, equals(capabilityMatrix[entry.key]),
          reason: '${entry.key}: the declared guarantee set moved');
    }
  });

  test('localStorage: conditionalWrite false AND the pipeline refuses it '
      'without allowSingleWriterStorage, bytes untouched; succeeds with '
      'the flag', () async {
    final state = <String, String>{};
    final storage = AisetWebLocalStorageStorage.withBackend(
        backend: FakeLocalStorageBackend(state: state),
        storageKey: webStorageKey(namespace: 'ns', documentId: 'doc'));
    await storage.createIfAbsent(initialSource);
    final envelopeBefore = state['aiset/ns/doc'];

    // (a) The capability table itself.
    expect(storage.capabilities.conditionalWrite, isFalse);

    // (b) Without the flag: the pipeline refuses at the gate.
    final refused = AisetService()
      ..register(AisetDocumentRegistration(
        documentId: 'cfg',
        storage: storage,
        descriptorSource: descriptor,
        // allowSingleWriterStorage defaults to false
      ));
    await refused.load('cfg', principal: Principal.demo());
    final pair = await refused.revisionPair('cfg', principal: Principal.demo());
    final result = await refused.applyOperations('cfg',
        const [AisetOperation(kind: AisetOperationKind.set, path: '/a', valueText: '7')],
        expected: pair, principal: Principal.demo());
    expect(result.stored, isFalse);
    expect(result.failure!.code, equals(AisetErrorCode.unsupportedCapability),
        reason: 'SPEC.md 8/10: a write through a no-CAS adapter is refused');
    expect(result.failure!.detail, contains(storage.capabilities.note),
        reason: 'the refusal names the limitation verbatim (note, not silence)');
    // The bytes are provably untouched — the envelope never changed.
    expect(state['aiset/ns/doc'], equals(envelopeBefore),
        reason: 'the refusal wrote zero bytes');
    expect((await storage.read()).sourceText, equals(initialSource));

    // (c) WITH the explicit single-writer flag: the write proceeds.
    final allowed = AisetService()
      ..register(AisetDocumentRegistration(
        documentId: 'cfg',
        storage: storage,
        descriptorSource: descriptor,
        allowSingleWriterStorage: true, // the host owns the single-writer rule
      ));
    await allowed.load('cfg', principal: Principal.demo());
    final pair2 = await allowed.revisionPair('cfg', principal: Principal.demo());
    final ok = await allowed.applyOperations('cfg',
        const [AisetOperation(kind: AisetOperationKind.set, path: '/a', valueText: '7')],
        expected: pair2, principal: Principal.demo());
    expect(ok.stored, isTrue, reason: '${ok.failure}');
    expect((await storage.read()).sourceText, isNot(equals(initialSource)),
        reason: 'the accepted single-writer write really landed');
  });

  test('a lying host (conditionalWrite true, compareAndSwap ignores '
      'expectedRevision) is passed through UNCHANGED by the bridge', () async {
    // The bridge cannot police the host: it forwards the host's claims
    // verbatim and the host's answer verbatim. The honesty burden is the
    // host CONTRACT's, not the bridge's (SPEC.md 10). This test
    // PINS that the bridge performs no check the host can slip past.
    final host = _LyingHost(initialSource, 'host-v1');
    final bridge = AisetHostBridgeStorage(host);

    // (1) The false flag is forwarded verbatim, not downgraded or
    // re-derived.
    expect(bridge.capabilities.conditionalWrite, isTrue,
        reason: 'a host claiming CAS keeps the claim through the bridge');
    expect(bridge.capabilities.mode, equals(StorageMode.hostApi));
    expect(bridge.capabilities.validationAuthority,
        equals(ValidationAuthority.none)); // declared, unchanged

    // (2) A stale-expectation CAS is accepted as committed because the
    // HOST ignored the expectation. The bridge reports the
    // host's `committed` faithfully — it cannot know the host lied.
    final stale = await bridge.compareAndSwap(
        expectedRevision: 'sha256:definitely-not-the-host-token',
        sourceText: '{ a: 99 }');
    expect(stale.status, equals(AisetCommitStatus.committed),
        reason: 'the bridge forwards the host verdict; the LOST UPDATE is '
            'the host contract violation the flags were supposed to declare');
    expect(stale.revision, equals('host-v2'),
        reason: 'the host token passes through; the bridge never computes one');
    // The proof the lie has teeth: an out-of-band token still committed.
    expect(host.text, equals('{ a: 99 }'));
  });

  test('remote service profile: conditionalWrite true, loadLkg true, '
      'backup false; document_api: validationAuthority none, no LKG', () {
    final t = AisetFakeTransport();
    final service = AisetRemoteServiceStorage(
            AisetRemoteConfig(transport: t, base: '/api', documentId: 'd'))
        .capabilities;
    expect(service.conditionalWrite, isTrue);
    expect(service.loadLkg, isTrue,
        reason: 'the /load/lkg route exists on the baseline (amendment 10)');
    expect(service.backup, isFalse,
        reason: 'no route lists/reads individual .back slots; the '
            'capability is surfaced, not imitated (amendment 11)');
    expect(service.validationAuthority, equals(ValidationAuthority.descriptor),
        reason: 'the aiset_service backend runs the descriptor '
            'validation, so its acceptance is authoritative (amendment 10)');

    final doc = AisetRemoteDocumentApiStorage(
            AisetRemoteConfig(transport: t, base: '/api', documentId: 'd'))
        .capabilities;
    expect(doc.validationAuthority, equals(ValidationAuthority.none),
        reason: 'a dumb byte store performs no descriptor validation; the '
            'library validates locally, which amendment 10 is '
            'explicit is NOT server-side protection');
    expect(doc.loadLkg, isFalse);
    expect(doc.backup, isFalse);
  });

  test('the document_api advertisedCapabilities seam can LOWER but never '
      'RAISE a flag', () {
    final t = AisetFakeTransport();
    final raised = AisetRemoteDocumentApiStorage(
      AisetRemoteConfig(transport: t, base: '/api', documentId: 'd'),
      advertisedCapabilities: const AisetStorageCapabilities(
          mode: StorageMode.remoteApi,
          persistent: true,
          conditionalWrite: true,
          crossContextConcurrency: true,
          sourcePreservation: true,
          backup: true, // try to RAISE backup above the wire shape's false
          history: true, // and history
          loadLkg: true, // and LKG
          changeNotifications: false,
          note: 'advertisement'),
    ).capabilities;
    expect(raised.backup, isFalse,
        reason: 'amendment 11 binds a promise to CODE, not an advertisement');
    expect(raised.loadLkg, isFalse);
    expect(raised.history, isFalse);

    final lowered = AisetRemoteDocumentApiStorage(
      AisetRemoteConfig(transport: t, base: '/api', documentId: 'd'),
      advertisedCapabilities: const AisetStorageCapabilities(
          mode: StorageMode.remoteApi,
          persistent: true,
          conditionalWrite: false, // LOWER it: a sharded, non-atomic server
          crossContextConcurrency: true,
          sourcePreservation: true,
          backup: false,
          history: false,
          loadLkg: false,
          changeNotifications: false,
          note: 'advertisement'),
    ).capabilities;
    expect(lowered.conditionalWrite, isFalse,
        reason: 'a verified-weaker server lowers the flag and the '
            'pipeline gate then engages');
  });

}
