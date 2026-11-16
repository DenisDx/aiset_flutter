/// The real browser bindings: the platform
/// `localStorage` and `IndexedDB` behind the narrow backend
/// interfaces of this package.
///
/// Compiled only for a browser build (the conditional
/// export in `facade.dart`); this file is the type-checked
/// proof, verified by `dart compile js` of
/// `web/compile_smoke.dart`, that the whole binding
/// layer is correct against the modern
/// `dart:js_interop` + `package:web` APIs (never `dart:html`).
///
/// Mapping to the backend interfaces, and the exact
/// platform facts they rest on:
///
/// * [LocalStorageWebStorage] is the synchronous
///   [AisetWebStorageBackend] over `window.localStorage`.
///   A `QuotaExceededError` DOMException from `setItem` is
///   [AisetWebStorageProblem.quotaExceeded] — per the
///   HTML storage spec, `setItem` throws it only when
///   "value cannot be stored", leaving the previous value untouched;
///   the getter/accessor throwing `SecurityError`
///   (opaque origin, policy-blocked storage) is
///   [AisetWebStorageProblem.unavailable], never an
///   absent key (`SPEC.md` amendment 11, STO-05).
/// * [IndexedDbWebStore] is the [AisetWebStoreBackend] over
///   `window.indexedDB`. One database, one object store
///   (`documents`), plain string values under string keys — the
///   adapter hands the store its JSON envelope as a
///   string so no structured-clone of a custom object
///   is part of the layout. The
///   readwrite transaction is created once per
///   [AisetWebObjectStore.runReadWrite] call; the body's
///   `get`/`put` are issued on that one
///   transaction, and the call completes only after the
///   transaction's `complete`/`abort` event (the commit
///   point), never on a bare request result.
///
/// The IDB serialization the adapter's honesty rests on
/// is a property of the PLATFORM (readwrite transactions
/// on one object store are serialized per origin), not
/// of this file; the fake in `test/test_utils/` models it
/// explicitly.
library;

import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import '../envelope.dart';
import '../kv_backend.dart';
import '../object_store_backend.dart';

/// The platform localStorage backend.
final class LocalStorageWebStorage implements AisetWebStorageBackend {
  /// Resolves the platform storage once. A
  /// `window.localStorage` access that throws (opaque
  /// origin, policy-blocked storage) marks the backend
  /// unavailable instead of failing the constructor: the
  /// adapter reports unavailability as a
  /// `STORAGE_ERROR` outcome (`SPEC.md` amendment 11).
  LocalStorageWebStorage() {
    try {
      _storage = web.window.localStorage;
      // Touch it once: some platforms surface the
      // blocked-storage error on first access rather
      // than on the getter.
      _storage?.getItem(_probeKey);
    } on Object {
      _storage = null;
    }
  }

  static const String _probeKey = 'aiset.probe';

  web.Storage? _storage;

  @override
  bool get available => _storage != null;

  @override
  String? getItem(String key) {
    final storage = _require();
    try {
      return storage.getItem(key);
    } on Object catch (error) {
      throw _map(error, 'getItem');
    }
  }

  @override
  void setItem(String key, String value) {
    final storage = _require();
    try {
      storage.setItem(key, value);
    } on Object catch (error) {
      throw _map(error, 'setItem');
    }
  }

  @override
  void removeItem(String key) {
    final storage = _require();
    try {
      storage.removeItem(key);
    } on Object catch (error) {
      throw _map(error, 'removeItem');
    }
  }

  web.Storage _require() {
    final storage = _storage;
    if (storage == null) {
      throw const AisetWebStorageException(
        AisetWebStorageProblem.unavailable,
        detail: 'window.localStorage is blocked in this context',
      );
    }
    return storage;
  }

  /// The platform error → the backend's problem classes.
  /// `QuotaExceededError` is a capacity refusal;
  /// `SecurityError` on a live handle is a policy block;
  /// anything else keeps its detail and reports a
  /// generic failure.
  AisetWebStorageException _map(Object error, String operation) {
    // A DOMException crosses the interop boundary as its own JS
    // type; the pattern binds it without the platform-
    // inconsistent `is` check the analyzer warns about.
    if (error case final web.DOMException domError) {
      switch (domError.name) {
        case 'QuotaExceededError':
        case 'NS_ERROR_DOM_QUOTA_REACHED':
          return AisetWebStorageException(AisetWebStorageProblem.quotaExceeded,
              detail: '$operation: ${domError.message}');
        case 'SecurityError':
          _storage = null;
          return AisetWebStorageException(AisetWebStorageProblem.unavailable,
              detail: '$operation blocked by the browser: ${domError.message}');
      }
    }
    return AisetWebStorageException(AisetWebStorageProblem.failure,
        detail: '$operation: $error');
  }
}

/// The platform IndexedDB backend for one database
/// with one object store.
final class IndexedDbWebStore implements AisetWebStoreBackend {
  /// Creates the backend for [databaseName]. The
  /// single object store is [AisetWebEnvelopeCodes.storeName].
  IndexedDbWebStore({required this.databaseName});

  /// The IndexedDB database name, derived from the app
  /// namespace by the adapter (DECISION(idb-identity-layout)).
  final String databaseName;

  @override
  Future<AisetWebObjectStore> open() async {
    final web.IDBFactory factory;
    try {
      factory = web.window.indexedDB;
    } on Object catch (error) {
      throw AisetWebStoreException(AisetWebStoreProblem.unavailable,
          detail: 'window.indexedDB is not exposed: $error');
    }
    final web.IDBDatabase database;
    try {
      database = await _openRequest(factory);
    } on AisetWebStoreException {
      rethrow;
    } on Object catch (error) {
      throw AisetWebStoreException(AisetWebStoreProblem.unavailable,
          detail: 'the database could not be opened: $error');
    }
    return _IndexedDbStore(database: database);
  }

  /// Opens (and on first use creates) the database and its single
  /// object store. The store is created inside the
  /// versionchange transaction — the only place the
  /// platform allows it — and the open
  /// resolves to the database.
  Future<web.IDBDatabase> _openRequest(web.IDBFactory factory) {
    final request = factory.open(databaseName, _databaseVersion);
    final completer = Completer<web.IDBDatabase>();
    request.onupgradeneeded = (web.Event event) {
      // The event target of an upgrade IS this open
      // request; the pattern binds it without a
      // JS-interop `instanceof` check.
      if (event.target case final web.IDBOpenDBRequest opened) {
        if (opened.result case final web.IDBDatabase database) {
          if (!database.objectStoreNames.contains(kAisetStoreName)) {
            database.createObjectStore(kAisetStoreName);
          }
        }
      }
    }.toJS;
    request.onsuccess = (web.Event _) {
      completer.complete(request.result as web.IDBDatabase);
    }.toJS;
    request.onerror = (web.Event _) {
      completer.completeError(_mapOpenError(request));
    }.toJS;
    return completer.future;
  }

  /// The schema version of this adapter's database. A future
  /// layout change (a second store, an index)
  /// increments it and creates the delta in
  /// [onupgradeneeded] above; the envelope's own version field is
  /// independent of this number.
  static const int _databaseVersion = 1;

  AisetWebStoreException _mapOpenError(web.IDBOpenDBRequest request) {
    final error = request.error;
    final name = error?.name ?? 'unknown';
    final detail = 'open ${error?.message ?? ''}'.trim();
    // A blocked or version-deadlined open means this context
    // cannot use the storage right now — an availability
    // class, never "absent document" (amendment 11).
    if (name == 'VersionError' || name == 'InvalidStateError') {
      return AisetWebStoreException(AisetWebStoreProblem.failure,
          detail: '$name: $detail');
    }
    return AisetWebStoreException(AisetWebStoreProblem.unavailable, detail: '$name: $detail');
  }
}

/// The object-store facade over a live database
/// connection.
final class _IndexedDbStore implements AisetWebObjectStore {
  _IndexedDbStore({required this.database});

  final web.IDBDatabase database;

  @override
  Future<String?> get(String key) {
    // A read through ONE single-request transaction:
    // the same serialized path a write takes, so a read can never
    // observe a half-applied commit. (Amendment 10's
    // "localStorage MUST NOT claim multi-key transactionality"
    // has no IndexedDB counterpart: IDB transactions ARE
    // the mechanism, which is exactly why this adapter exists.)
    return guard(() {
      final transaction = database.transaction(kAisetStoreName.toJS, 'readonly');
      final request = transaction.objectStore(kAisetStoreName).get(key.toJS);
      return _requestString(request);
    });
  }

  @override
  Future<T> runReadWrite<T>(
      Future<AisetTransactionOutcome<T>> Function(AisetWebTransaction transaction) body) {
    return guard(() async {
      final transaction = database.transaction(kAisetStoreName.toJS, 'readwrite');
      // The settle events are wired BEFORE the body
      // runs. `complete` and `abort` are queued tasks on the
      // transaction; attaching the listeners only after the last
      // request's microtask chain would risk missing a commit
      // that lands first. Wired up front, whichever
      // event comes is caught exactly once.
      final settled = Completer<void>();
      transaction.oncomplete = (web.Event _) {
        if (!settled.isCompleted) settled.complete();
      }.toJS;
      transaction.onabort = (web.Event _) {
        if (settled.isCompleted) return;
        settled.completeError(_mapTransactionError(transaction.error));
      }.toJS;
      // The rollback/abort paths below never await `settled`:
      // mark its future listened-to so a deliberate abort
      // cannot surface as an unhandled async error. The commit
      // path awaits the SAME future and still receives the error.
      settled.future.catchError((Object _) {});
      final facade = _IndexedDbTransaction(transaction: transaction);
      AisetTransactionOutcome<T> outcome;
      try {
        outcome = await body(facade);
      } on Object {
        // The adapter refused or the container was corrupt: the
        // transaction stores nothing. Rethrow the body's own
        // failure unchanged (an adapter's STORAGE_ERROR outcome
        // must not be reclassified into a commit problem).
        _abortIfActive(transaction);
        rethrow;
      }
      if (outcome is AisetTransactionRollback<T>) {
        _abortIfActive(transaction);
        return outcome.value;
      }
      // A commit: the value is reported only AFTER the transaction
      // finished — `complete` is IndexedDB's commit point
      // (`SPEC.md` amendment 11's "the UI MUST NOT show saved
      // before the write is confirmed"). A commit failure
      // (quota, backend rollback) errors here and the adapter
      // maps it at the commit boundary.
      await settled.future;
      return outcome.value;
    });
  }

  /// Runs [action], turning a synchronous platform throw
  /// (SecurityError, InvalidStateError on a closed
  /// connection) into the backend's failure classes rather
  /// than letting a raw exception reach the adapter.
  Future<T> guard<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on AisetWebStoreException {
      rethrow;
    } on Object catch (error) {
      throw _mapDatabaseError(error);
    }
  }

  void _abortIfActive(web.IDBTransaction transaction) {
    try {
      transaction.abort();
    } on Object {
      // Already finished or aborted; there is nothing to undo.
    }
  }

  AisetWebStoreException _mapDatabaseError(Object error) {
    if (error case final web.DOMException domError) {
      switch (domError.name) {
        case 'QuotaExceededError':
          return AisetWebStoreException(AisetWebStoreProblem.quotaExceeded,
              detail: 'refusal: ${domError.message}');
        case 'SecurityError':
          return AisetWebStoreException(AisetWebStoreProblem.unavailable,
              detail: 'blocked by the browser: ${domError.message}');
      }
    }
    return AisetWebStoreException(AisetWebStoreProblem.failure, detail: '$error');
  }

  AisetWebStoreException _mapTransactionError(web.DOMException? error) {
    final name = error?.name ?? 'AbortError';
    final detail = error?.message ?? 'the transaction rolled back';
    switch (name) {
      case 'QuotaExceededError':
        // The commit-time capacity refusal
        // (`SPEC.md` amendment 11: quota never damages the
        // previous version; amendment 26, STO-05: a storage-side
        // outcome, never an "absent document"). The
        // transaction rolled back with it, which is what
        // makes `rejected` honest at the adapter.
        return AisetWebStoreException(AisetWebStoreProblem.quotaExceeded, detail: detail);
      case 'AbortError':
        return AisetWebStoreException(AisetWebStoreProblem.aborted, detail: detail);
      default:
        return AisetWebStoreException(AisetWebStoreProblem.failure, detail: '$name: $detail');
    }
  }
}

/// The transaction facade the adapter's body reads
/// and writes through — ONE readwrite transaction per facade,
/// which is what the adapter's `conditionalWrite: true`
/// claim rests on.
final class _IndexedDbTransaction implements AisetWebTransaction {
  /// Creates the facade for [transaction].
  _IndexedDbTransaction({required this.transaction});

  /// The live readwrite transaction every request below is
  /// issued on.
  final web.IDBTransaction transaction;

  @override
  Future<String?> get(String key) {
    final request = transaction.objectStore(kAisetStoreName).get(key.toJS);
    return _requestString(request);
  }

  @override
  Future<void> put(String key, String value) {
    final request = transaction.objectStore(kAisetStoreName).put(value.toJS, key.toJS);
    return _requestCompleted(request).then((_) {});
  }
}

/// Awaits one IDB request and decodes its string result
/// (`null` for a missing key).
Future<String?> _requestString(web.IDBRequest request) {
  final completer = Completer<String?>();
  request.onsuccess = (web.Event _) {
    if (completer.isCompleted) return;
    final result = request.result;
    if (result.isUndefinedOrNull) {
      // The key is not in the store. Absent is an
      // answer, distinct from a failure (`SPEC.md` amendment 11).
      completer.complete(null);
      return;
    }
    if (result.isA<JSString>()) {
      completer.complete((result as JSString).toDart);
      return;
    }
    // A stored value that is not a string — foreign data in
    // our store, which our layout never writes. An invalid-container
    // class, never an absent document and never a silent re-parse.
    completer.completeError(const AisetWebStoreException(AisetWebStoreProblem.failure,
        detail: 'the stored value is not a string'));
  }.toJS;
  request.onerror = (web.Event _) {
    if (completer.isCompleted) return;
    completer.completeError(_mapRequestError(request.error));
  }.toJS;
  return completer.future;
}

/// Awaits one IDB request that carries no useful value.
Future<Object?> _requestCompleted(web.IDBRequest request) {
  final completer = Completer<Object?>();
  request.onsuccess = (web.Event _) {
    if (!completer.isCompleted) completer.complete(request.result);
  }.toJS;
  request.onerror = (web.Event _) {
    if (!completer.isCompleted) completer.completeError(_mapRequestError(request.error));
  }.toJS;
  return completer.future;
}

AisetWebStoreException _mapRequestError(web.DOMException? error) {
  final name = error?.name ?? 'unknown';
  final detail = error?.message ?? '';
  switch (name) {
    case 'QuotaExceededError':
      return AisetWebStoreException(AisetWebStoreProblem.quotaExceeded, detail: detail);
    case 'SecurityError':
      return AisetWebStoreException(AisetWebStoreProblem.unavailable, detail: detail);
    case 'AbortError':
      return AisetWebStoreException(AisetWebStoreProblem.aborted, detail: detail);
    default:
      return AisetWebStoreException(AisetWebStoreProblem.failure, detail: '$name: $detail');
  }
}

/// The platform localStorage backend.
///
/// The factory the facade exposes: a browser
/// build calls it and gets [LocalStorageWebStorage], the
/// VM stub throws [UnsupportedError].
AisetWebStorageBackend createLocalStorageBackend() => LocalStorageWebStorage();

/// The platform IndexedDB backend for [databaseName].
///
/// The factory the facade exposes: a browser build calls
/// it and gets [IndexedDbWebStore] for the namespace-derived
/// database; the VM stub throws [UnsupportedError].
AisetWebStoreBackend createIndexedDbBackend({required String databaseName}) =>
    IndexedDbWebStore(databaseName: databaseName);
