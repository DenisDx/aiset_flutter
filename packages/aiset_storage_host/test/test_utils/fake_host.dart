/// A scripted fake host for the `aiset_storage_host` tests:
/// every host method plays a pre-set [AisetHostReadResult] /
/// [AisetHostCommitOutcome] / [AisetHostCreateOutcome] (or throws
/// what the script says), and records the calls so a test can
/// assert WHICH host methods the bridge did and did not
/// invoke (the create-discipline and no-blind-write proofs).
library;

import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_storage_host/aiset_storage_host.dart';

/// One line of the fake's call log.
enum FakeHostCall { read, compareAndSwap, createIfAbsent, capabilities }

/// The scripted behavior of a fake host.
class FakeHostScript {
  /// Creates a script with the default answers: a
  /// present empty document, a committed write, a created
  /// initial document, and CAS-capable flags.
  FakeHostScript({
    this.readResult = const AisetHostReadPresent(
        text: '{}',
        revision: 'rev-0',
      ),
    this.commitOutcome = const AisetHostCommitCommitted(revision: 'rev-1'),
    this.createOutcome,
    this.throwOnRead,
    this.throwOnCommit,
    this.throwOnCreate,
    this.conditionalWrite = true,
    this.crossContextConcurrency = true,
    this.persistent = true,
    this.loadLkg = false,
    this.note = 'fake host place',
  });

  /// The answer the next (and every following) `read` gives.
  AisetHostReadResult readResult;

  /// The answer `compareAndSwap` gives.
  AisetHostCommitOutcome commitOutcome;

  /// The answer `createIfAbsent` gives. `null` means the fake keeps
  /// the interface's DEFAULT refusal — the honest story of a host
  /// without an atomic create.
  AisetHostCreateOutcome? createOutcome;

  /// Thrown by `read` when set (instead of answering [readResult]).
  Object? throwOnRead;

  /// Thrown by `compareAndSwap` when set.
  Object? throwOnCommit;

  /// Thrown by `createIfAbsent` when set.
  Object? throwOnCreate;

  /// The capability flags the fake declares — deliberately
  /// settable so the anti-inflation test proves the bridge
  /// copies rather than upgrades.
  final bool conditionalWrite;

  /// See [conditionalWrite].
  final bool crossContextConcurrency;

  /// See [conditionalWrite].
  final bool persistent;

  /// See [conditionalWrite].
  final bool loadLkg;

  /// See [conditionalWrite].
  final String note;
}

/// The [AisetHostStorage] the tests script.
class FakeHost implements AisetHostStorage {
  /// Wraps [script].
  FakeHost(this.script);

  /// The behavior program.
  final FakeHostScript script;

  /// Every call in order, with the arguments the bridge
  /// passed — the evidence for "NO create was attempted" and
  /// "the host's token traveled unchanged".
  final List<(FakeHostCall, Map<String, Object?>)> calls = [];

  /// The number of calls of [kind] so far.
  int count(FakeHostCall kind) =>
          calls.where((entry) => entry.$1 == kind).length;

  @override
  AisetStorageCapabilities get capabilities {
    calls.add((FakeHostCall.capabilities, const {}));
    return AisetStorageCapabilities(
      mode: StorageMode.hostApi,
      persistent: script.persistent,
      conditionalWrite: script.conditionalWrite,
      crossContextConcurrency: script.crossContextConcurrency,
      sourcePreservation: true,
      backup: false,
      history: false,
      loadLkg: script.loadLkg,
      changeNotifications: false,
      note: script.note,
    );
  }

  @override
  Future<AisetHostReadResult> read() async {
    calls.add((FakeHostCall.read, const {}));
    final thrower = script.throwOnRead;
    if (thrower != null) throw thrower;
    return script.readResult;
  }

  @override
  Future<AisetHostCommitOutcome> compareAndSwap({
    required String expectedRevision,
    required String sourceText,
  }) async {
    calls.add((FakeHostCall.compareAndSwap,
        {'expectedRevision': expectedRevision, 'sourceText': sourceText}));
    final thrower = script.throwOnCommit;
    if (thrower != null) throw thrower;
    return script.commitOutcome;
  }

  @override
  Future<AisetHostCreateOutcome> createIfAbsent(String sourceText) async {
    calls.add((FakeHostCall.createIfAbsent, {'sourceText': sourceText}));
    final thrower = script.throwOnCreate;
    if (thrower != null) throw thrower;
    // A scripted null keeps the DEFAULT honest refusal
    // (exactly what `AisetHostOptionalCreate` supplies for a
    // real host without an atomic create).
    return script.createOutcome ??
        const AisetHostCreateUnsupported(
          'The host does not provide an atomic create-if-absent for its place; '
          'the initial document must be created by the host through its own '
          'means (SPEC.md amendment 11: seeding needs a confirmed absence)',
        );
  }
}

/// A host that declares ONE FIXED [AisetStorageCapabilities] object
/// verbatim — every flag, including the ones [FakeHost] pins in
/// its own body — and composes the interface's honest default create
/// in through [AisetHostOptionalCreate].
///
/// Two proofs live here:
///
/// * the anti-inflation test needs a host that says NO to every
///   concurrency promise and NO to
///   `loadLkg`/`backup`/`history`/`changeNotifications`,
///   and also sets `validationAuthority` and
///   `sourcePreservation` — knobs [FakeHost] does not expose;
/// * a real host without an atomic create does not implement
///   [AisetHostStorage.createIfAbsent] at all, it mixes
///   [AisetHostOptionalCreate] in. This class is that
///   shape, so the default refusal is tested through the
///   composition the contract documents rather than through a
///   hand-written refusal.
final class HostWithDeclaredCapabilities extends Object
    with AisetHostOptionalCreate
    implements AisetHostStorage {
  /// Declares [declaredCapabilities] and answers reads with
  /// [readResult].
  HostWithDeclaredCapabilities({
    required this.declaredCapabilities,
    this.readResult = const AisetHostReadAbsent(),
    this.commitOutcome = const AisetHostCommitRejected(reason: 'not scripted'),
  });

  /// The capability set returned verbatim.
  final AisetStorageCapabilities declaredCapabilities;

  /// The scripted read answer.
  final AisetHostReadResult readResult;

  /// The scripted write answer.
  final AisetHostCommitOutcome commitOutcome;

  /// The calls made, in order.
  final List<FakeHostCall> calls = [];

  @override
  AisetStorageCapabilities get capabilities {
    calls.add(FakeHostCall.capabilities);
    return declaredCapabilities;
  }

  @override
  Future<AisetHostReadResult> read() async {
    calls.add(FakeHostCall.read);
    return readResult;
  }

  @override
  Future<AisetHostCommitOutcome> compareAndSwap({
    required String expectedRevision,
    required String sourceText,
  }) async {
    calls.add(FakeHostCall.compareAndSwap);
    return commitOutcome;
  }

  // createIfAbsent comes from AisetHostOptionalCreate: the honest
  // refusal of a host without an atomic create.
}
