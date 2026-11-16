import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_storage_web/aiset_storage_web.dart';
import 'package:test/test.dart';

import 'test_utils/fake_indexed_db.dart';
import 'test_utils/fake_local_storage.dart';
import 'test_utils/helpers.dart';

/// Byte identity through both Web adapters, pinned at the
/// level `SPEC.md` amendment 3 demands: the stored text is the
/// original text, and the revision is the
/// core's `sourceRevisionOfText` over it (UTF-8,
/// BOM character counted as content) — the same
/// token `aiset_storage_io` computes, so one revision
/// means one thing across the local adapters.
///
/// Platform facts these cases rest on (HTML Web storage
/// spec, verified by reading the spec text during this
/// slice):
///
/// * localStorage `setItem` stores the value verbatim in
///   the origin's map ("If value cannot be stored, throw a
///   QuotaExceededError. Set this's map[key] to value.");
///   there is NO newline normalization, so CRLF survives;
/// * both backends hold UTF-16 code units (a JS string in, a
///   JS string out), so the BOM character U+FEFF, the
///   astral characters, and an EMPTY document all round-trip.
void main() {
  void roundTripThroughLocalStorage(String label, String source) {
    test('web_local_storage: $label round-trips byte-identically', () async {
      final backend = FakeLocalStorageBackend();
      final storage = AisetWebLocalStorageStorage.withBackend(
        backend: backend,
        storageKey: webStorageKey(namespace: 'ns', documentId: 'doc'),
      );
      final created = await storage.createIfAbsent(source);
      expect(created.status, AisetCommitStatus.committed, reason: created.detail);
      final stored = await storage.read();
      expect(stored.sourceText, source, reason: 'the text is the exact value stored');
      expect(utf8ListOf(stored.sourceText), utf8ListOf(source),
          reason: 'and so are its bytes');
      expect(stored.revision, revisionOf(source));
      expect(created.revision, revisionOf(source),
          reason: 'the commit reports the same token read reports');
      expect(stored.loadedFrom, 'web_local_storage',
          reason: 'the read names the exact backend, not just the mode');
      expect(stored.metadata['storage'], 'web_local_storage');
      // A no-change CAS is byte-identical too: the
      // write path preserves as exactly as the read path.
      final again = await storage.compareAndSwap(
          expectedRevision: stored.revision, sourceText: stored.sourceText);
      expect(again.status, AisetCommitStatus.committed);
      expect(await storage.read(), isA<AisetStoredDocument>());
      expect((await storage.read()).sourceText, source);
    });
  }

  void roundTripThroughIndexedDb(String label, String source) {
    test('web_indexed_db: $label round-trips byte-identically', () async {
      final backend = FakeIndexedDbBackend();
      final storage = AisetWebIndexedDbStorage.withBackend(
        backend: backend,
        documentKey: 'doc',
      );
      final created = await storage.createIfAbsent(source);
      expect(created.status, AisetCommitStatus.committed, reason: created.detail);
      final stored = await storage.read();
      expect(stored.sourceText, source);
      expect(utf8ListOf(stored.sourceText), utf8ListOf(source));
      expect(stored.revision, revisionOf(source));
      expect(stored.loadedFrom, 'web_indexed_db');
      expect(stored.metadata['storage'], 'web_indexed_db');
      final again = await storage.compareAndSwap(
          expectedRevision: stored.revision, sourceText: stored.sourceText);
      expect(again.status, AisetCommitStatus.committed);
      expect((await storage.read()).sourceText, source);
    });
  }

  // The four cases amendment 3 + this slice's brief
  // require, run through BOTH adapters.
  const cases = <(String, String)>[
    ('plain text with comments', '// keep me\n{ a: 1,\n  name: "x" }  // tail\n'),
    ('a leading BOM character as content', '\uFEFF{ a: 1 }'),
    ('CRLF line endings', '{\r\n  a: 1,\r\n}\r\n'),
    ('astral characters', '{ note: "setting \u{1F600} emoji \u{1D11E}" }'),
    ('the empty document', ''),
  ];
  for (final (label, text) in cases) {
    roundTripThroughLocalStorage(label, text);
    roundTripThroughIndexedDb(label, text);
  }

  test('both adapters agree on the revision token for the same text',
      () async {
    // The cross-adapter consistency rule: one document,
    // both modes, ONE revision token —
    // because both compute `sourceRevisionOfText`, the same
    // function the pipeline's CAS pair uses. A mode
    // switch (2E-c) compares tokens the same way.
    const source = '\uFEFF{ a: 1,\r\n note: "\u{1F600}" }';
    final local = AisetWebLocalStorageStorage.withBackend(
      backend: FakeLocalStorageBackend(),
      storageKey: webStorageKey(namespace: 'ns', documentId: 'doc'),
    );
    final db = AisetWebIndexedDbStorage.withBackend(
      backend: FakeIndexedDbBackend(),
      documentKey: 'doc',
    );
    await local.createIfAbsent(source);
    await db.createIfAbsent(source);
    expect((await local.read()).revision, revisionOf(source));
    expect((await db.read()).revision, (await local.read()).revision);
  });
}
