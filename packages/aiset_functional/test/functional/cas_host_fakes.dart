/// The scripted `host_api` hosts for
/// `cas_across_adapters_test.dart`: the bridge
/// translates exactly one host call into one port
/// answer, so the fake only needs to play a
/// scripted [AisetHostCommitOutcome] and keep its
/// bytes observable.
library;

import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_storage_host/aiset_storage_host.dart';

import 'cas_support.dart';

/// A host whose compareAndSwap answer is scripted.
class ScriptedHost implements AisetHostStorage {
  ScriptedHost({
    required this.text,
    required this.token,
    required this.outcome,
    this.newToken,
    this.currentToken,
  });
  String text;
  String token;
  final String outcome;
  final String? newToken;
  final String? currentToken;
  int casCalls = 0;

  @override
  AisetStorageCapabilities get capabilities => const AisetStorageCapabilities(
      mode: StorageMode.hostApi,
      persistent: true,
      conditionalWrite: true,
      crossContextConcurrency: true,
      sourcePreservation: true,
      backup: false,
      history: false,
      loadLkg: false,
      changeNotifications: false,
      note: 'scripted fake host');

  @override
  Future<AisetHostReadResult> read() async =>
      AisetHostReadPresent(text: text, revision: token);

  @override
  Future<AisetHostCommitOutcome> compareAndSwap(
      {required String expectedRevision, required String sourceText}) async {
    casCalls++;
    switch (outcome) {
      case 'committed':
        text = sourceText;
        token = newToken ?? 'host-next';
        return AisetHostCommitCommitted(revision: newToken ?? 'host-next');
      case 'committed-blind':
        // Ignores expectedRevision entirely (the lying host).
        text = sourceText;
        token = newToken ?? 'host-next';
        return AisetHostCommitCommitted(revision: newToken ?? 'host-next');
      case 'conflict':
        return AisetHostCommitConflict(currentRevision: currentToken);
      case 'uncertain':
        return const AisetHostCommitUncertain(reason: 'connection lost mid-save');
      case 'uncertain-landed':
        // The write DID land and the ACK was lost — the amendment-8
        // shape: uncertainty, with real state behind it.
        text = sourceText;
        token = newToken ?? 'host-next';
        return const AisetHostCommitUncertain(reason: 'connection lost mid-save');
      default:
        throw StateError('unknown outcome $outcome');
    }
  }

  @override
  Future<AisetHostCreateOutcome> createIfAbsent(String sourceText) async =>
      const AisetHostCreateRejected(reason: 'not scripted');
}

class NoCasHost implements AisetHostStorage {
  String text = initialSource;

  @override
  AisetStorageCapabilities get capabilities => const AisetStorageCapabilities(
      mode: StorageMode.hostApi,
      persistent: true,
      conditionalWrite: false, // the honest declaration
      crossContextConcurrency: false,
      sourcePreservation: true,
      backup: false,
      history: false,
      loadLkg: false,
      changeNotifications: false,
      note: 'host place without an atomic conditional write');

  @override
  Future<AisetHostReadResult> read() async =>
      AisetHostReadPresent(text: text, revision: 'host-v1');

  int casCalls = 0;

  @override
  Future<AisetHostCommitOutcome> compareAndSwap(
      {required String expectedRevision, required String sourceText}) async {
    casCalls++;
    return const AisetHostCommitRejected(reason: 'this place has no conditional write');
  }

  @override
  Future<AisetHostCreateOutcome> createIfAbsent(String sourceText) async =>
      const AisetHostCreateUnsupported('no atomic create here');
}
