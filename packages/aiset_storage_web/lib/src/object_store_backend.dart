/// The narrow asynchronous object-store backend of the
/// `web_indexed_db` adapter.
///
/// This interface is deliberately the shape of an IndexedDB object
/// store and nothing more. The properties the adapter's guarantees
/// rest on:
///
/// * [AisetWebStoreBackend.open] hands the adapter a connection to
///   one database with one object store; the creation callback runs
///   inside the versionchange transaction, the only place a store may
///   be created.
/// * [AisetWebObjectStore.runReadWrite] starts ONE readwrite
///   transaction and hands the caller its facade. Every read and write
///   the caller issues through that facade belongs to the SAME
///   transaction. The returned future completes only AFTER the outcome
///   the body chose has taken effect: committed and durable
///   ([AisetTransactionCommit]), or rolled back with nothing written
///   ([AisetTransactionRollback]).
/// * Within one origin, readwrite transactions over the same object
///   store are SERIALIZED by the backend: a transaction sees the store
///   exactly as the last committed transaction left it, and its own
///   writes become visible as one unit. That is the difference from
///   localStorage, and it is what makes a compare-and-swap honest here:
///   the read, the comparison and the write all happen inside one
///   transaction, so no other writer can slip between them — in this
///   tab or in any other tab of the same origin.
///
/// The Dart continuation between a [AisetWebTransaction.get] future
/// completing and the [AisetWebTransaction.put] call runs while the
/// SAME transaction is still active: a transaction stays alive through
/// the completion chain of its own requests, and the adapter issues
/// every next request immediately from such a continuation — never
/// after an await on non-transaction state — so a write never lands
/// outside the transaction that checked for it.
library;

/// Why an object-store operation failed, in classes the adapter maps
/// onto distinct port outcomes.
enum AisetWebStoreProblem {
  /// The platform has no such storage for this context, or the
  /// database could not be opened at all. Maps to `STORAGE_ERROR`
  /// (`SPEC.md` amendment 11: an unavailable backend is never an
  /// absent document).
  unavailable,

  /// The commit was refused because the origin is over its storage
  /// budget (IndexedDB's QuotaExceededError, reported at commit time);
  /// the whole transaction rolled back. Maps to
  /// `AisetCommitStatus.rejected` — quota is a STORAGE-side outcome,
  /// never an "absent document" (amendments 11 and 26, STO-05), and
  /// the rollback is what proves the previous version survived.
  quotaExceeded,

  /// The transaction was aborted or rolled back by the
  /// backend (a version change, an unexpected abort), outside the
  /// adapter's own deliberate refusal path. The outcome of the
  /// write cannot be established: `AisetCommitStatus.uncertain` on a
  /// write, `STORAGE_ERROR` on a read (amendment 8: re-read, never
  /// blind retry).
  aborted,

  /// Anything else the backend reported. Same conservative mapping as
  /// [aborted]: never "absent".
  failure,
}

/// A backend failure. Carries the [problem] and a short technical
/// [detail]; never a stored value.
final class AisetWebStoreException implements Exception {
  /// Creates the failure.
  const AisetWebStoreException(this.problem, {this.detail = ''});

  /// Which class of failure this is.
  final AisetWebStoreProblem problem;

  /// A short technical note for diagnostics. Never a value.
  final String detail;

  @override
  String toString() => 'AisetWebStoreException(${problem.name}, $detail)';
}

/// What the body of a [AisetWebObjectStore.runReadWrite] decides about
/// its transaction. The two cases are the only things a
/// transaction can be asked to do at the end: let it commit, or roll
/// it back.
sealed class AisetTransactionOutcome<T> {
  /// The outcome base is const-constructible so both
  /// variants can be const.
  const AisetTransactionOutcome();

  /// The value the body reports to the adapter, whatever happens to
  /// the transaction.
  T get value;
}

/// The body wrote what it meant to write: COMMIT the transaction.
/// The [AisetWebObjectStore.runReadWrite] future completes with
/// [value] only AFTER the commit finished; a commit-time quota refusal
/// or rollback completes it with the matching
/// [AisetWebStoreException] instead.
final class AisetTransactionCommit<T> extends AisetTransactionOutcome<T> {
  /// The commit outcome reporting [value].
  const AisetTransactionCommit(this.value);

  @override
  final T value;
}

/// The body refused and wants nothing kept: ROLL the transaction back
/// (aborting it if it is still active), then complete the
/// [AisetWebObjectStore.runReadWrite] future with [value]. Nothing of
/// this transaction becomes visible — a refusal
/// stores nothing, pinned by the interleaved-writers test.
final class AisetTransactionRollback<T> extends AisetTransactionOutcome<T> {
  /// The rollback outcome reporting [value].
  const AisetTransactionRollback(this.value);

  @override
  final T value;
}

/// One live readwrite transaction over the store.
///
/// The futures of [get] and [put] complete within the transaction;
/// the transaction's writes land as one unit when the body returns
/// [AisetTransactionCommit], or not at all when it returns
/// [AisetTransactionRollback] or throws.
abstract interface class AisetWebTransaction {
  /// The value stored under [key] at this transaction's view of the
  /// store, or `null` when the key is not present.
  ///
  /// A store- or transaction-level failure is an
  /// [AisetWebStoreException], never a null: "absent" and "could not
  /// read" stay distinct (`SPEC.md` amendment 11).
  Future<String?> get(String key);

  /// Stores [value] under [key] as part of this transaction. The
  /// value becomes visible only when the transaction commits.
  ///
  /// A request-level refusal (e.g. a quota failure detected at request
  /// time) fails the future with an [AisetWebStoreException] and the
  /// transaction rolls back, so the previous version survives.
  Future<void> put(String key, String value);
}

/// The connection facade over the single object store of the
/// adapter's database.
abstract interface class AisetWebObjectStore {
  /// The value stored under [key], or `null` when the key is not
  /// present, read through one single-request transaction.
  ///
  /// This is the same transaction machinery as [runReadWrite] with no
  /// write in it, so a read never observes a half-applied commit in
  /// the same origin — the adapter reads through the queue and never
  /// bypasses it with raw state access.
  Future<String?> get(String key);

  /// Runs [body] inside one readwrite transaction.
  ///
  /// * body returns [AisetTransactionCommit] → the transaction is
  ///   committed and the future completes with the outcome's value
  ///   AFTER the commit; a commit failure (quota, backend rollback)
  ///   completes it with the matching [AisetWebStoreException] after
  ///   everything rolled back;
  /// * body returns [AisetTransactionRollback] → the transaction is
  ///   aborted (nothing becomes visible) and the future completes with
  ///   the outcome's value;
  /// * body throws → the transaction is aborted and the future
  ///   completes with the SAME error the body threw, not reclassified:
  ///   an adapter's own outcome (a corrupt-envelope storage failure,
  ///   say) survives its rollback path intact.
  ///
  /// A body that issues no write commits an empty transaction: nothing
  /// is stored.
  Future<T> runReadWrite<T>(
      Future<AisetTransactionOutcome<T>> Function(AisetWebTransaction transaction) body);
}

/// The object-store backend the IndexedDB adapter runs on.
abstract interface class AisetWebStoreBackend {
  /// Connects to the adapter's database and single object store,
  /// creating the store on first open.
  ///
  /// Throws [AisetWebStoreException] with
  /// [AisetWebStoreProblem.unavailable] when the platform gives this
  /// context no such storage — that is availability, distinct from an
  /// empty store (`SPEC.md` amendments 10 and 11).
  Future<AisetWebObjectStore> open();
}
