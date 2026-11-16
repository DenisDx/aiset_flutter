import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_storage_web/aiset_storage_web.dart';
import 'package:test/test.dart';

import 'test_utils/fake_indexed_db.dart';
import 'test_utils/fake_local_storage.dart';
import 'test_utils/helpers.dart';

/// Persistence across adapter re-instantiation
/// over the SAME fake backend: the
/// capability `persistent: true` means the document
/// outlives the ADAPTER (and, on the platform, the
/// document and the session) — the data lives in
/// the backend, not in the adapter's memory
/// (`SPEC.md` amendment 10; `aiset_storage_io` pins the
/// same property through a real file).
void main() {
  group('web_local_storage', () {
    test('a fresh adapter over the same backend reads the committed '
        'document with the same revision', () async {
      final backend = FakeLocalStorageBackend();
      final key = webStorageKey(namespace: 'ns', documentId: 'doc');
      final first =
          AisetWebLocalStorageStorage.withBackend(backend: backend, storageKey: key);
      await first.createIfAbsent('{ a: 1 }');
      final revision = (await first.read()).revision;

      // A second adapter instance ("the next page
      // load") over the same origin storage.
      final second =
          AisetWebLocalStorageStorage.withBackend(backend: backend, storageKey: key);
      final stored = await second.read();
      expect(stored.sourceText, '{ a: 1 }');
      expect(stored.revision, revision, reason: 'the token survives the instance');

      // And the second instance can keep writing where the
      // first stopped — one revision chain across
      // instances.
      final moved =
          await second.compareAndSwap(expectedRevision: revision, sourceText: '{ a: 2 }');
      expect(moved.status, AisetCommitStatus.committed);
      final third =
          AisetWebLocalStorageStorage.withBackend(backend: backend, storageKey: key);
      expect((await third.read()).revision, revisionOf('{ a: 2 }'));
    });

    test('the document survives a backend handle refresh',
        () async {
      // A second FakeLocalStorageBackend over the SAME shared
      // map is a second "browser tab": the map, not the
      // instance, holds the data.
      final state = <String, String>{};
      final key = webStorageKey(namespace: 'ns', documentId: 'doc');
      await AisetWebLocalStorageStorage.withBackend(
              backend: FakeLocalStorageBackend(state: state), storageKey: key)
          .createIfAbsent('{ a: "persisted" }');
      final otherTab = AisetWebLocalStorageStorage.withBackend(
        backend: FakeLocalStorageBackend(state: state),
        storageKey: key,
      );
      expect((await otherTab.read()).sourceText, '{ a: "persisted" }');
    });
  });

  group('web_indexed_db', () {
    test('a fresh adapter over the same database reads the committed '
        'document with the same revision', () async {
      final database = FakeIndexedDbDatabase();
      final first = AisetWebIndexedDbStorage.withBackend(
        backend: FakeIndexedDbBackend(database: database),
        documentKey: 'doc',
      );
      await first.createIfAbsent('{ a: 1 }');
      final revision = (await first.read()).revision;

      final second = AisetWebIndexedDbStorage.withBackend(
        backend: FakeIndexedDbBackend(database: database),
        documentKey: 'doc',
      );
      final stored = await second.read();
      expect(stored.sourceText, '{ a: 1 }');
      expect(stored.revision, revision);
      final moved =
          await second.compareAndSwap(expectedRevision: revision, sourceText: '{ a: 2 }');
      expect(moved.status, AisetCommitStatus.committed);
      expect((await first.read()).revision, revisionOf('{ a: 2 }'),
          reason: 'the first instance sees the second\'s commit: '
              'one store, several adapters');
    });

    test('the store keeps ONLY this document\'s key and never leaks '
        'adapter state into the value', () async {
      // The envelope is a plain string in the store: a host
      // inspecting the database sees the container, not Dart
      // object state.
      final database = FakeIndexedDbDatabase();
      final storage = AisetWebIndexedDbStorage.withBackend(
          backend: FakeIndexedDbBackend(database: database), documentKey: 'doc');
      await storage.createIfAbsent('{ a: 1 }');
      expect(database.state.keys, ['doc']);
      final raw = database.state['doc']!;
      expect(raw, isA<String>());
      expect(raw, contains('"text":"{ a: 1 }"'),
          reason: 'the source text rides verbatim in the container');
    });
  });
}
