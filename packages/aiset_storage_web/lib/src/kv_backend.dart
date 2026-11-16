/// The narrow synchronous key-value backend of the
/// `web_local_storage` adapter.
///
/// This interface is deliberately the shape
/// of browser localStorage and nothing more:
///
/// * [getItem] answers the stored string, or `null` when the key
///   is not there;
/// * [setItem] writes a whole value, and a
///   successful return means the value is the key's value
///   now;
/// * [removeItem] is idempotent;
/// * every operation is SYNCHRONOUS. One
///   operation runs to completion before any other JavaScript in
///   the same document — the JS run-to-completion property.
///   Between two separate calls, other code MAY run:
///   another task, another timer callback, or another tab of
///   the same origin. There is NO multi-operation atomicity and
///   NO multi-key transaction. The port's CAS is
///   therefore NOT expressible on this backend as an
///   operation-level guarantee (the check and the
///   write are two calls), and the adapter says so
///   honestly instead of pretending otherwise: see the
///   capability note on `AisetWebLocalStorageStorage`.
///
/// Failure is expressed by throwing; the
/// [AisetWebStorageBackend.unavailable] flag separates
/// "the platform gives us no such storage" (SecurityError in
/// a blocked third-party context) from a quota rejection, so
/// the adapter keeps unavailable, quota and
/// corruption distinct (`SPEC.md`
/// amendments 10 and 11, STO-05).
///
/// The real browser implementation lives behind a
/// conditional import; tests run against an in-memory
/// fake with exactly these semantics.
library;

/// What a backend operation reports when it fails.
///
/// The classes are the ones the port distinguishes
/// (`SPEC.md` amendment 11: "an absent document, an
/// invalid source, a forbidden access and a network or
/// storage failure are four different results").
enum AisetWebStorageProblem {
  /// The backend itself is not reachable: the
  /// platform has no such storage for this context. An adapter
  /// maps this to `STORAGE_ERROR`, never to
  /// [AisetWebStorageProblem.absent].
  unavailable,

  /// The write exceeded the storage quota. The
  /// previous value is untouched — the browser did not
  /// partially apply the set. An adapter maps this to
  /// `AisetCommitStatus.rejected`.
  quotaExceeded,

  /// The backend failed in a way this classification
  /// has no finer name for (a read the backend itself
  /// refused, an unexpected exception). Maps to `STORAGE_ERROR`
  /// on a read and `AisetCommitStatus.uncertain` on a write
  /// whose landing cannot be established.
  failure,
}

/// A backend failure. Carries the [problem] and a short
/// technical [detail]; never a stored value.
final class AisetWebStorageException implements Exception {
  /// Creates the failure.
  const AisetWebStorageException(this.problem, {this.detail = ''});

  /// Which class of failure this is.
  final AisetWebStorageProblem problem;

  /// A short technical note for diagnostics. Never a value.
  final String detail;

  @override
  String toString() => 'AisetWebStorageException(${problem.name}, $detail)';
}

/// The synchronous key-value backend of the localStorage adapter.
abstract interface class AisetWebStorageBackend {
  /// Whether the platform gives this context any
  /// such storage at all. `false` is availability,
  /// distinct from an empty store.
  bool get available;

  /// The stored value under [key], or `null` when the key
  /// is not present.
  ///
  /// Throws [AisetWebStorageException] with
  /// [AisetWebStorageProblem.unavailable] when the backend is not
  /// reachable, and with [AisetWebStorageProblem.failure] when the
  /// read itself fails — a failed read is never reported as
  /// an absent key (`SPEC.md` amendment 11, STO-05).
  String? getItem(String key);

  /// Stores [value] under [key], replacing any previous value
  /// atomically with respect to other JavaScript IN THIS
  /// DOCUMENT. Returns normally only when the value is
  /// stored.
  ///
  /// Throws [AisetWebStorageException] with
  /// [AisetWebStorageProblem.quotaExceeded] when the write does
  /// not fit; the previous value stays exactly as it
  /// was (`SPEC.md` amendment 11: a quota refusal must not damage
  /// the previous version).
  void setItem(String key, String value);

  /// Removes [key]. Removing an absent key is a no-op.
  void removeItem(String key);
}
