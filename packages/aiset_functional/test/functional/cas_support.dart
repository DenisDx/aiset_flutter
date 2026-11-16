/// Shared fixtures and the uniform invariant battery for
/// `cas_across_adapters_test.dart` (the file stays under the
/// suite's line budget; the scenario DATA would otherwise live in a
/// sibling library exactly like the preservation family's
/// `preservation_scenarios.dart`).
///
/// Nothing here depends on Python or on
/// `AISET_PYTHON_BASELINE`.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:aiset_core/aiset_core.dart';
import 'package:test/test.dart';

/// The document id every scenario registers under.
const String documentId = 'cfg';

/// The stored source every race starts from.
const String initialSource = '{ a: 1 }';

/// The pipeline candidate for `set /a 7` over [initialSource].
const String candidateSeven = '{ a: 7 }';

/// The second writer's candidate (`set /a 44`).
const String candidateFortyFour = '{ a: 44 }';

/// The minimal descriptor: one integer `/a`, declared
/// `reload` so the application state is named, not defaulted.
const String descriptor = '''
{ descriptor_version: "1.0", project: "cas-func", config_version: "1",
  root: { type: "object",
    children: { a: { type: "int", minimum: 0, maximum: 100, apply: "reload" } } } }
''';

/// The `set /a 7` operation.
AisetOperation set7() =>
    const AisetOperation(kind: AisetOperationKind.set, path: '/a', valueText: '7');

/// The `set /a 44` operation (the second writer's batch).
AisetOperation set44() =>
    const AisetOperation(kind: AisetOperationKind.set, path: '/a', valueText: '44');

/// Registers [storage] in a fresh [AisetService] and loads it.
Future<AisetService> serviceOn(AisetStorage storage, {bool allow = false}) async {
  final service = AisetService()
    ..register(AisetDocumentRegistration(
      documentId: documentId,
      storage: storage,
      descriptorSource: descriptor,
      allowSingleWriterStorage: allow,
    ));
  await service.load(documentId, principal: Principal.demo());
  return service;
}

/// The revision pair a writer presents.
Future<RevisionPair> pairOf(AisetService service) =>
    service.revisionPair(documentId, principal: Principal.demo());

/// The failure a throwing [body] raises, or `null` when it completes.
Future<AisetFailure?> captureFailure(Future<Object?> Function() body) async {
  try {
    await body();
    return null;
  } on AisetFailure catch (failure) {
    return failure;
  }
}

/// The uniform two-writer invariant battery: exactly one
/// commit wins; the loser is refused (its specific
/// class is asserted by the caller against the declared capabilities); the
/// loser never silently rewrote; the committed revision matches the
/// adapter's storage model; and the post-race state re-parses.
void expectCasInvariants({
  required String adapter,
  required List<AisetWriteResult> results,
  required String Function() storedText,
  required String Function() storedRevision,
  required bool Function(String text, String revision) revisionIdentity,
}) {
  final winners = results.where((r) => r.stored).toList();
  final losers = results.where((r) => !r.stored).toList();
  expect(winners, hasLength(1),
      reason: '$adapter: exactly one commit wins the two-writer race; got '
          '${results.map((r) => '${r.stored}/${r.failure?.code}').toList()}');
  expect(losers, hasLength(1));
  final loser = losers.single;
  expect(loser.failure, isNotNull);
  expect(AisetErrorCode.all, contains(loser.failure!.code),
      reason: '$adapter: the loser names a stable code');
  expect(loser.applicationState, isNull);
  expect(storedText(), equals(winners.single.candidateText),
      reason: '$adapter: the state after the race is the winner candidate');
  expect(storedText(), isNot(equals(loser.candidateText)),
      reason: '$adapter: the loser candidate is not in the store');
  expect(storedRevision(), equals(winners.single.revision),
      reason: '$adapter: the store holds the revision the winner reported');
  expect(revisionIdentity(storedText(), winners.single.revision), isTrue,
      reason: '$adapter: the committed revision matches the storage model');
  final reparsed = parse(storedText());
  expect(reparsed.toSource(), equals(storedText()),
      reason: '$adapter: the post-race state is a whole, lossless document');
}

/// A live spawned process with eager line-buffered stdout —
/// the same handshake protocol as
/// `aiset_storage_io/test/test_utils/helpers.dart`'s `LiveWorker`,
/// reimplemented here because that helper is private to
/// the io package's tests and is not importable from this
/// aggregator (test code is not a package's public surface).
final class Proc {
  Proc._with(this._process) {
    _sub = _process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .where((line) => line.trim().isNotEmpty)
        .map((line) => line.trimRight())
        .listen(_lines.add, onDone: () => _done = true);
    _process.stderr.transform(utf8.decoder).listen(_stderr.write);
  }

  /// Starts the io package's race worker with [args]. The VM resolves the
  /// spawned script's package config by walking up from the script, so the
  /// worker sees `aiset_core` and `aiset_storage_io`.
  /// [raceWorkerPath] is the io package's `test/race_worker.dart`,
  /// resolved by the suite that spawns it.
  static Future<Proc> startRaceWorker(String raceWorkerPath, List<String> args) async {
    return Proc._with(
        await Process.start(Platform.resolvedExecutable, [raceWorkerPath, ...args]));
  }

  final Process _process;
  late final StreamSubscription<String> _sub;
  final List<String> _lines = [];
  final StringBuffer _stderr = StringBuffer();
  bool _done = false;
  int _cursor = 0;

  /// The next stdout line, waiting for it.
  Future<String> next() async {
    final deadline = DateTime.now().add(const Duration(seconds: 90));
    while (_cursor >= _lines.length) {
      if (_done) {
        throw StateError('worker exited; lines=$_lines stderr: $_stderr');
      }
      if (DateTime.now().isAfter(deadline)) {
        throw StateError('no line within 90s; have $_lines');
      }
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    return _lines[_cursor++];
  }

  /// The worker's `RESULT …` lines once it exits cleanly.
  Future<List<String>> finish() async {
    final code = await _process.exitCode;
    await Future<void>.delayed(const Duration(milliseconds: 10));
    await _sub.cancel();
    if (code != 0) throw StateError('worker exit $code; stderr: $_stderr');
    return _lines.where((line) => line.startsWith('RESULT')).toList();
  }
}
