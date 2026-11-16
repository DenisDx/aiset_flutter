/// The in-memory fake of the asynchronous IndexedDB-style
/// object-store backend.
///
/// Fidelity contract — this fake models the platform
/// properties the adapter's claims rest on, and NOTHING
/// the adapter does not rely on:
///
/// * one [FakeIndexedDbDatabase] is one origin's
///   database: the committed map, the serialized transaction
///   QUEUE and the event log live on the database, so
///   several [FakeIndexedDbBackend] instances over one
///   database model several connections — or, in the real
///   world, several TABS — sharing one store.
/// * READWRITE transactions on the store are SERIALIZED:
///   they run one after another in start order through the
///   database's queue, and a transaction's
///   writes become visible as one unit at its commit — the
///   per-origin serialization the real backend provides and
///   that the adapter's `crossContextConcurrency: true` rests
///   on. (A real IDB overlaps readonly transactions more
///   freely; the fake serializes reads through the SAME
///   queue, which is stronger than the platform but models the
///   property the adapter needs: a read never observes a
///   half-applied commit.)
/// * a `get` inside a transaction answers the store as the
///   LAST COMMITTED transaction left it, plus this
///   transaction's own uncommitted write set (real IDB
///   requests see their own transaction's changes);
/// * a body that throws, or returns
///   [AisetTransactionRollback], rolls everything back: none
///   of the transaction's writes become visible;
/// * a commit-time quota refusal (the written state exceeding
///   [FakeIndexedDbDatabase.quota]) rolls the WHOLE
///   transaction back and fails the run with
///   [AisetWebStoreProblem.quotaExceeded] — the real IndexedDB
///   behavior of a transaction failing at commit with
///   QuotaExceededError and leaving the store as it was;
/// * a failed `get` is an exception, never a null (absent vs
///   failed stay distinct, amendment 11).
///
/// What a fake CANNOT model (stated honestly, and in
/// the slice report): the real IndexedDB runs its store
/// off-thread with the event loop interleaving other JS between
/// request completions; a transaction can go INACTIVE if its
/// continuation awaits NON-transaction work, silently
/// losing writes; versionchange/`blocked` races; per-origin
/// eviction under storage pressure. The fake therefore
/// cannot prove the adapter avoids those platform footguns —
/// only the code path (every write goes through the
/// SAME [AisetWebTransaction] its `get` came from; the
/// only awaits inside the critical section are that
/// transaction's own requests, per the backend-interface
/// contract) plus the `dart compile js` proof of the real
/// bindings carry that part of the guarantee. What the fake DOES
/// prove is the ADAPTER'S LOGIC: that its CAS is a
/// single-transaction read-compare-write the serialized queue
/// makes race-free for concurrent writers — the exact scenario
/// two tabs create.
library;

import 'package:aiset_storage_web/aiset_storage_web.dart';

/// The shared "database" of the fake: state, quota, the
/// serialization queue and the event log. Two backends over one
/// database are two connections to one origin store.
final class FakeIndexedDbDatabase {
  /// Creates an empty database with a byte budget.
  FakeIndexedDbDatabase({this.quota = 50 * 1024 * 1024});

  /// The committed store contents.
  final Map<String, String> state = <String, String>{};

  /// The byte budget over the stored values; a transaction whose
  /// writes would exceed it fails AT COMMIT with
  /// [AisetWebStoreProblem.quotaExceeded] and rolls back.
  int quota;

  /// The transaction log, for the serialization assertions:
  /// `begin <n> (<kind>)`, `get <n> <key>`,
  /// `put <n> <key>`, `commit <n>`, `rollback <n>`.
  final List<String> eventLog = <String>[];

  /// The single serialization queue of this
  /// store — the fake's model of the platform property the
  /// adapter's transaction claim rests on.
  Future<void> queue = Future<void>.value();

  /// When set, called after every `get` a READWRITE
  /// transaction issues: `afterGetOf(transactionId, key)`.
  /// The anti-inflation test uses it to start a
  /// SECOND, complete readwrite transaction (an independent
  /// "tab" adapter) in the window between this
  /// transaction's read and its commit — the
  /// strongest mid-transaction interference a fake can
  /// schedule. It proves the queue cannot be
  /// bypassed: the foreign transaction is ENQUEUED behind
  /// the running one, so the store never sees two
  /// readwriters interleave.
  void Function(int transactionId, String key)? afterGetOf;

  /// When set, the next COMMITTED transaction with writes
  /// fails at commit time with it (one-shot) and
  /// rolls back — the fake's model of a backend commit
  /// failure (QuotaExceededError and its cousins). A
  /// failure the adapter must classify as
  /// `uncertain` is injected here, not via a poisoned
  /// queue (which reports an unhandled-error timing
  /// artifact in the test zone).
  Object? failNextCommit;

  /// Transaction counter (ids in [eventLog]).
  int transactions = 0;

  int get usedBytes => state.values.fold(0, (sum, value) => sum + value.length);

  /// When set, the next `get` fails with it (one-shot): the
  /// fake's model of a request the backend REFUSES — never
  /// reported as an absent key (amendment 11, STO-05).
  Object? failNextGet;

  /// Consumes [failNextGet] and raises it, if set.
  void consumeGetFailure() {
    final injected = failNextGet;
    if (injected == null) return;
    failNextGet = null;
    if (injected is AisetWebStoreException) throw injected;
    throw AisetWebStoreException(AisetWebStoreProblem.failure,
        detail: injected.toString());
  }
}

/// The fake object-store backend.
final class FakeIndexedDbBackend implements AisetWebStoreBackend {
  /// Creates a backend connection to [database]; pass none for a
  /// private database (single-adapter tests).
  FakeIndexedDbBackend({
    FakeIndexedDbDatabase? database,
    this.available = true,
  }) : database = database ?? FakeIndexedDbDatabase();

  /// The origin database this connection reaches.
  final FakeIndexedDbDatabase database;

  /// Whether this context can reach IndexedDB at all.
  bool available;

  /// When set, the next `open()` fails with it
  /// (one-shot). An [AisetWebStoreException] is thrown as
  /// given; anything else maps to
  /// [AisetWebStoreProblem.unavailable].
  Object? failNextOpen;

  @override
  Future<AisetWebObjectStore> open() async {
    final failure = failNextOpen;
    if (failure != null) {
      failNextOpen = null;
      if (failure is AisetWebStoreException) throw failure;
      throw const AisetWebStoreException(AisetWebStoreProblem.unavailable,
          detail: 'the open failed (fake)');
    }
    if (!available) {
      throw const AisetWebStoreException(AisetWebStoreProblem.unavailable,
          detail: 'IndexedDB is not available to this context');
    }
    return _FakeStore(database);
  }
}

final class _FakeStore implements AisetWebObjectStore {
  _FakeStore(this._db);

  final FakeIndexedDbDatabase _db;

  @override
  Future<String?> get(String key) {
    // A read through the SAME serialized queue as a write:
    // never a bypass, never a torn view.
    return _enqueue('readonly', (id) async {
      await Future<void>.delayed(Duration.zero); // off-thread round trip
      _db.eventLog.add('get $id $key');
      _db.consumeGetFailure();
      // A read-only transaction settles too; the log stays
      // begin/close balanced for the serialization assertions.
      _db.eventLog.add('commit $id (read)');
      return _db.state[key];
    });
  }

  @override
  Future<T> runReadWrite<T>(
      Future<AisetTransactionOutcome<T>> Function(AisetWebTransaction transaction) body) {
    return _enqueue<T>('readwrite', (id) async {
      final writes = <String, String>{};
      final scoped = _FakeTransaction(id, _db, writes);
      final AisetTransactionOutcome<T> outcome;
      try {
        outcome = await body(scoped);
      } on Object {
        // A throwing body rolls everything back; the failure is
        // re-thrown UNCHANGED — the adapter's own outcome (a
        // corrupt-envelope STORAGE_ERROR, say) must survive its
        // rollback path (backend-interface contract).
        _db.eventLog.add('rollback ${scoped.debugId}');
        scoped.settled = true;
        rethrow;
      }
      scoped.settled = true;
      switch (outcome) {
        case AisetTransactionCommit<T>():
          _commit(scoped.debugId, writes);
          return outcome.value;
        case AisetTransactionRollback<T>():
          _db.eventLog.add('rollback ${scoped.debugId}');
          return outcome.value;
      }
    });
  }

  Future<T> _enqueue<T>(String kind, Future<T> Function(int id) run) {
    final id = ++_db.transactions;
    // `begin` is logged when the transaction STARTS RUNNING —
    // at the queue tail — not when it is requested: real
    // IDB serializes the REQUEST chains the same way, and the
    // serialization test reads this log.
    final future = _db.queue.then((_) {
      _db.eventLog.add('begin $id ($kind)');
      return run(id);
    });
    // The queue tail waits for THIS transaction to settle before
    // the next one starts — serialization, not overlap. Errors
    // do not wedge the queue.
    _db.queue = future.then<void>(
      (_) {},
      onError: (Object _) {},
    );
    return future;
  }

  void _commit(int id, Map<String, String> writes) {
    if (writes.isEmpty) {
      _db.eventLog.add('commit $id (no writes)');
      return;
    }
    final injected = _db.failNextCommit;
    if (injected != null) {
      _db.failNextCommit = null;
      _db.eventLog.add('rollback $id (injected)');
      if (injected is AisetWebStoreException) throw injected;
      throw AisetWebStoreException(AisetWebStoreProblem.aborted,
          detail: injected.toString());
    }
    // The quota is evaluated at COMMIT time, exactly like a
    // real IndexedDB transaction failing with QuotaExceededError
    // when its changes are stored — and the whole transaction
    // rolls back with it.
    final projected = _projectedBytes(writes);
    if (projected > _db.quota) {
      _db.eventLog.add('rollback $id (quota)');
      throw AisetWebStoreException(AisetWebStoreProblem.quotaExceeded,
          detail: 'the commit would need $projected bytes over a '
              '${_db.quota}-byte budget');
    }
    _db.state.addAll(writes);
    _db.eventLog.add('commit $id');
  }

  int _projectedBytes(Map<String, String> writes) {
    var total = 0;
    for (final entry in _db.state.entries) {
      final replaced = writes[entry.key];
      total += (replaced ?? entry.value).length;
    }
    for (final entry in writes.entries) {
      if (!_db.state.containsKey(entry.key)) total += entry.value.length;
    }
    return total;
  }
}

final class _FakeTransaction implements AisetWebTransaction {
  _FakeTransaction(this.debugId, this._db, this._writes);

  /// The id for the event log.
  final int debugId;

  final FakeIndexedDbDatabase _db;

  /// This transaction's uncommitted write set. Reads inside the
  /// transaction see it (real IDB semantics: a request sees
  /// the transaction's own changes).
  final Map<String, String> _writes;

  /// Whether the transaction settled; a request issued
  /// afterwards is refused (the fake cannot
  /// silently drop writes the way a real inactive transaction
  /// does).
  bool settled = false;

  @override
  Future<String?> get(String key) async {
    _checkActive();
    await Future<void>.delayed(Duration.zero); // off-thread round trip
    _db.eventLog.add('get $debugId $key');
    final writes = _writes;
    if (writes.containsKey(key)) return writes[key];
    _failIfInjected();
    final value = _db.state[key];
    _db.afterGetOf?.call(debugId, key);
    return value;
  }

  @override
  Future<void> put(String key, String value) async {
    _checkActive();
    await Future<void>.delayed(Duration.zero);
    _db.eventLog.add('put $debugId $key');
    _writes[key] = value;
  }


  /// A failed `get` is an exception, never a null
  /// (absent vs failed stay distinct, amendment 11): the fake's
  /// one-shot read failure is consumed and raised.
  void _failIfInjected() => _db.consumeGetFailure();

  void _checkActive() {
    if (settled) {
      throw const AisetWebStoreException(AisetWebStoreProblem.aborted,
          detail: 'the transaction is already settled');
    }
  }
}
