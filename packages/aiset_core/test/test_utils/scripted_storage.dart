/// The scripted storage port for the bootstrap tests: it
/// answers each member with what the scenario says (or throws
/// it), records EVERY call, and keeps the bytes it was handed so a
/// test can prove that a run wrote nothing.
///
/// The call log is the point. `SPEC.md` amendment 11 fixes the ORDER the
/// bootstrap runs in (the source is decided from the parameters
/// before anything is read) and its seed rule (only a
/// CONFIRMED absence may be created into —
/// acceptance STO-05/STO-06). Both are claims about what was
/// NOT called, which only a recording double can show.
library;

import 'package:aiset_core/aiset_core.dart';

/// The port members a scripted storage can be asked for.
enum ScriptedCall {
  /// [AisetStorage.read].
  read,

  /// [AisetStorage.compareAndSwap].
  compareAndSwap,

  /// [AisetStorage.createIfAbsent].
  createIfAbsent,

  /// [AisetStorage.capabilities]. It is a declaration, not a
  /// document access, and the bootstrap legitimately reads
  /// it to cross-check the delivered adapter against the chosen
  /// mode (`SPEC.md` amendment 10: no hidden substitution).
  capabilities,
}

/// The capability set the scripted storages declare by
/// default: the memory mode, ephemeral, in-isolate CAS,
/// no backup and no LKG — so an LKG test has to ask for it
/// explicitly and cannot get it by accident.
const AisetStorageCapabilities kScriptedMemoryCaps = AisetStorageCapabilities(
  mode: StorageMode.memory,
  persistent: false,
  conditionalWrite: true,
  crossContextConcurrency: false,
  sourcePreservation: true,
  backup: false,
  history: false,
  loadLkg: false,
  changeNotifications: false,
  note: 'scripted store: ephemeral, no backup chain',
);

/// A [AisetStorage] whose every answer is scripted.
///
/// [reads] is consumed one entry per `read()` call and its
/// LAST entry repeats, so a scenario says "absent, then the seeded
/// bytes" without enumerating the re-reads the pipeline happens to
/// perform. An entry that is an [AisetStoredDocument] is the
/// answer; anything else is THROWN, which is how the port reports
/// absence (`NOT_FOUND`), refusal and failure.
final class ScriptedStorage implements AisetStorage {
  /// Scripts the answers. A create or write that is neither
  /// scripted nor throwable is a scenario bug and fails loudly.
  ScriptedStorage({
    AisetStorageCapabilities? capabilities,
    List<Object> reads = const [],
    this.createResult,
    this.createThrows,
    this.writeResult,
    this.writeThrows,
  })  : declaredCapabilities = capabilities ?? kScriptedMemoryCaps,
        reads = List<Object>.of(reads);

  /// What [capabilities] answers.
  final AisetStorageCapabilities declaredCapabilities;

  /// The successive `read()` answers (see the class doc).
  final List<Object> reads;

  /// The answer `createIfAbsent` gives, when it answers a
  /// result rather than throwing.
  final AisetCommitResult? createResult;

  /// The exception `createIfAbsent` throws, when it refuses that way.
  final Object? createThrows;

  /// The answer `compareAndSwap` gives.
  final AisetCommitResult? writeResult;

  /// The exception `compareAndSwap` throws.
  final Object? writeThrows;

  /// Every member the run used, in order.
  final List<ScriptedCall> calls = [];

  /// The source text each create attempt was handed, in order. The
  /// proof that a seed either travelled verbatim or never
  /// travelled at all.
  final List<String> createTexts = [];

  /// The source text each conditional write was handed, in order. A
  /// non-empty list in a scenario that should not write is the
  /// blind-write defect.
  final List<String> writeTexts = [];

  /// How many times [kind] was requested.
  int count(ScriptedCall kind) => calls.where((entry) => entry == kind).length;

  /// Whether the run touched the DOCUMENT at all: a read,
  /// a conditional write or a create. The observable STO-06
  /// proof for a parameter rejection.
  int get documentCalls => count(ScriptedCall.read) +
      count(ScriptedCall.compareAndSwap) +
      count(ScriptedCall.createIfAbsent);

  @override
  AisetStorageCapabilities get capabilities {
    calls.add(ScriptedCall.capabilities);
    return declaredCapabilities;
  }

  @override
  Future<AisetStoredDocument> read() async {
    calls.add(ScriptedCall.read);
    if (reads.isEmpty) {
      throw StateError('the scenario scripted no read answer');
    }
    final answer = reads.length == 1 ? reads.single : reads.removeAt(0);
    if (answer is AisetStoredDocument) return answer;
    throw answer;
  }

  @override
  Future<AisetCommitResult> compareAndSwap({
    required String expectedRevision,
    required String sourceText,
  }) async {
    calls.add(ScriptedCall.compareAndSwap);
    writeTexts.add(sourceText);
    final thrown = writeThrows;
    if (thrown != null) throw thrown;
    final result = writeResult;
    if (result == null) throw StateError('the scenario scripted no conditional write');
    return result;
  }

  @override
  Future<AisetCommitResult> createIfAbsent(String sourceText) async {
    calls.add(ScriptedCall.createIfAbsent);
    createTexts.add(sourceText);
    final thrown = createThrows;
    if (thrown != null) throw thrown;
    final result = createResult;
    if (result == null) throw StateError('the scenario scripted no initial create');
    return result;
  }
}

/// The absent answer of the port's vocabulary — the one
/// read outcome a seed may act on (`SPEC.md` amendment 11).
AisetFailure absentFailure() =>
    AisetFailure(AisetErrorCode.notFound, 'nothing is stored yet');

/// A present document over [text] with the opaque token
/// [revision], shaped like an adapter's answer.
AisetStoredDocument present(String text, {String revision = 'sha256:current'}) =>
    AisetStoredDocument(sourceText: text, revision: revision, loadedFrom: 'scripted');
