/// Flutter-Web storage adapters for the Aiset pipeline
/// (`SPEC.md` amendments 10 and 11, slice 2E-b).
///
/// The package is pure Dart — no Flutter import, no
/// `dart:io`, no `dart:html` (LIB-03, like `aiset_core` and
/// `aiset_storage_io`). The real browser bindings are
/// `dart:js_interop` + `package:web`, behind a conditional
/// import so the package resolves and its storage
/// logic tests on the VM; a browser build
/// (`dart compile js` / `flutter build web`) compiles the
/// real bindings, and `web/compile_smoke.dart` is the entrypoint
/// that proves it.
///
/// Two `local` modes, deliberately DIFFERENT
/// guarantees (`SPEC.md` amendment 10: "localStorage and
/// IndexedDB, different guarantees"):
///
/// * [AisetWebLocalStorageStorage] — the
///   `web_local_storage` mode: the source text in one
///   synchronous localStorage key. Persistent and
///   source-preserving, but NO conditional write and NO
///   cross-tab coordination: the HTML storage spec
///   tells authors to assume there is no locking, and
///   the flags say exactly that (the
///   `allowSingleWriterStorage` mode of amendment 10).
/// * [AisetWebIndexedDbStorage] — the `web_indexed_db`
///   mode: one object store, the compare-and-swap executed
///   inside ONE readwrite transaction that the backend
///   serializes per origin — `conditionalWrite: true` and
///   `crossContextConcurrency: true`, with the test
///   evidence in `test/`.
///
/// The backend interfaces ([AisetWebStorageBackend],
/// [AisetWebStoreBackend] and their friends) are part of the
/// public surface: they are the seam the host or a test
/// injects, the same role `dart:io` plays for
/// `aiset_storage_io`. The internal envelope codec
/// (`lib/src/envelope.dart`) stays private: the storage
/// layout of these Web modes is OUR design — the
/// compatibility obligation binds the descriptor/template and
/// the config-file format, not the internal layout of a
/// browser backend, which has no Python counterpart.
///
/// What is NOT here, and why:
/// backup/history/LKG (a multi-write chain on either backend
/// cannot be atomic, and amendment 11 forbids emulating a
/// capability) and change notifications (a notification is
/// not a lock, amendment 10; nothing subscribes to storage
/// events). The initial create IS here, as the port's
/// [AisetStorage.createIfAbsent]: the localStorage adapter honors it
/// per browsing context only and the IndexedDB adapter
/// honors it with a real cross-context transaction, which is exactly
/// what each adapter's capability flags declare.
library;

export 'src/envelope.dart'
    show kAisetStoreName, webStorageKey, webStoreDatabaseName;
export 'src/kv_backend.dart'
    show AisetWebStorageBackend, AisetWebStorageException, AisetWebStorageProblem;
export 'src/object_store_backend.dart'
    show
        AisetTransactionCommit,
        AisetTransactionOutcome,
        AisetTransactionRollback,
        AisetWebObjectStore,
        AisetWebStoreBackend,
        AisetWebStoreException,
        AisetWebStoreProblem,
        AisetWebTransaction;
export 'src/web_indexed_db_storage.dart'
    show AisetWebIndexedDbSettings, AisetWebIndexedDbStorage;
export 'src/web_local_storage_storage.dart'
    show AisetWebLocalStorageSettings, AisetWebLocalStorageStorage;
