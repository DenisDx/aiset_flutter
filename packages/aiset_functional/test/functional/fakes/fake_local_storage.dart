/// The in-memory fake of the synchronous localStorage backend.
///
/// It models the platform's declared semantics
/// (`lib/src/kv_backend.dart`), not the adapter's hopes:
///
/// * one shared map per origin — the way several
///   adapter instances (several "tabs") see one localStorage;
/// * every operation is synchronous, and a
///   successful `setItem` means the value IS the key's value
///   when the call returns;
/// * `getItem` answers `null` exactly when the key
///   is absent; a read that FAILS is an exception, never
///   a null (`SPEC.md` amendment 11's separation);
/// * `setItem` throws [AisetWebStorageProblem.quotaExceeded]
///   when the new state exceeds [quota], leaving the
///   previous value untouched — the HTML spec's
///   "If value cannot be stored, throw a QuotaExceededError"
///   step order;
/// * [unavailable] models blocked/absent storage
///   (SecurityError at the platform): every
///   operation fails with [AisetWebStorageProblem.unavailable].
///
/// What a fake CANNOT model is the load-bearing property for the
/// capability flags: real localStorage is shared between
/// CONCURRENT JS contexts (separate tabs, possibly
/// separate threads/processes), and the HTML spec
/// tells authors to assume there is no locking between them.
/// Single-threaded Dart cannot interleave two synchronous
/// call sequences by itself. That is what [interleave]
/// is for: it runs another context's operation BETWEEN this
/// fake's `getItem` and `setItem` of one adapter call — the
/// exact realizable interleaving the spec's lost-update
/// example describes. `test/anti_inflation_test.dart` uses it to
/// demonstrate that a localStorage CAS CAN silently
/// overwrite a concurrent commit, which is why
/// `conditionalWrite` MUST stay false on this adapter.
library;

import 'package:aiset_storage_web/aiset_storage_web.dart';

/// The synchronous fake key-value backend.
final class FakeLocalStorageBackend implements AisetWebStorageBackend {
  /// Creates a backend sharing [state] (one origin's storage
  /// map); pass none for a fresh origin.
  FakeLocalStorageBackend({
    Map<String, String>? state,
    this.quota = 5 * 1024 * 1024,
    this.available = true,
  }) : state = state ?? <String, String>{};

  /// The shared storage map — one per origin, so a second
  /// adapter built over a second [FakeLocalStorageBackend]
  /// sharing this map behaves like a second tab.
  final Map<String, String> state;

  /// The total byte budget of the map's values.
  /// A `setItem` whose result would exceed it is refused with
  /// [AisetWebStorageProblem.quotaExceeded] and stores nothing.
  int quota;

  @override
  bool available;

  /// When set, the next `getItem` fails with
  /// [AisetWebStorageProblem.failure] (and the hook clears
  /// itself). Models a read the platform refuses for a
  /// reason other than absence — which the backend
  /// interface documents as an exception, never a null.
  Object? failNextGet;

  /// When set, the next `setItem` throws it instead of
  /// storing (and the hook clears itself). Used to model an
  /// unexplained write failure after the value was
  /// checked — the port's uncertainty class.
  Object? failNextSet;

  /// A one-shot callback run by [getItem] AFTER the
  /// value was read from the map and before it is returned —
  /// i.e. exactly between this backend's read and the
  /// caller's next operation. Tests set it to simulate "another
  /// context writes here". This is the fake's ONLY deviation from
  /// pure platform behavior, and it exists to model the
  /// concurrent-context property a single-threaded VM fake cannot
  /// otherwise reproduce: in a real browser, another tab's task
  /// (its own synchronous getItem→setItem pair) runs
  /// between this document's two operations. The
  /// adapter is unaware of the hook; the fidelity note in
  /// `test/anti_inflation_test.dart` and the slice report state it.
  void Function()? interleaveAfterRead;

  /// Every operation this backend served, in order, as
  /// `getItem key`/`setItem key`/`removeItem key` lines. The
  /// anti-inflation test asserts the adapter's CAS
  /// really is the TWO-OPERATION sequence the spec warns about —
  /// a single-op CAS would make that test's premise false.
  final List<String> operationLog = <String>[];

  int get _usedBytes =>
      state.values.fold(0, (sum, value) => sum + value.length);

  void _runInterleave() {
    final hook = interleaveAfterRead;
    if (hook == null) return;
    interleaveAfterRead = null; // one-shot: one foreign turn
    hook();
  }

  @override
  String? getItem(String key) {
    if (!available) {
      throw const AisetWebStorageException(AisetWebStorageProblem.unavailable,
          detail: 'localStorage is blocked for this origin');
    }
    operationLog.add('getItem $key');
    final failure = failNextGet;
    if (failure != null) {
      failNextGet = null;
      if (failure is AisetWebStorageException) throw failure;
      throw AisetWebStorageException(AisetWebStorageProblem.failure,
          detail: failure.toString());
    }
    final value = state[key];
    // The foreign context acts AFTER this read landed, exactly
    // where the HTML spec's "no locking mechanism" warning bites.
    _runInterleave();
    return value;
  }

  @override
  void setItem(String key, String value) {
    if (!available) {
      throw const AisetWebStorageException(AisetWebStorageProblem.unavailable,
          detail: 'localStorage is blocked for this origin');
    }
    operationLog.add('setItem $key');
    final failure = failNextSet;
    if (failure != null) {
      failNextSet = null;
      if (failure is AisetWebStorageException) throw failure;
      throw AisetWebStorageException(AisetWebStorageProblem.failure,
          detail: failure.toString());
    }
    // Quota is checked against the state this write
    // would produce; a refusal stores nothing (spec order:
    // throw BEFORE "Set this's map[key] to value").
    final previousLength = state[key]?.length ?? 0;
    if (_usedBytes - previousLength + value.length > quota) {
      throw const AisetWebStorageException(AisetWebStorageProblem.quotaExceeded,
          detail: 'the fake origin is over its byte budget');
    }
    state[key] = value;
  }

  @override
  void removeItem(String key) {
    if (!available) {
      throw const AisetWebStorageException(AisetWebStorageProblem.unavailable,
          detail: 'localStorage is blocked for this origin');
    }
    operationLog.add('removeItem $key');
    state.remove(key);
  }
}
