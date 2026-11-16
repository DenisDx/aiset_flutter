/// Service-level durability ORDER of the native-file commit, driven
/// through the real [AisetService] pipeline rather than through the raw
/// adapter (`SPEC.md` amendment 11: a committed
/// write leaves no half-state behind after a power
/// loss; amendment 8's commit stage). The unit suite
/// `aiset_storage_io/test/durability_seam_test.dart` proves the same sequence at the port
/// boundary; what belongs HERE is the ordering story as the
/// pipeline experiences it: the candidate the pipeline built is
/// what gets synced, a refused file sync reaches the caller as the
/// pipeline's documented refusal class with the previous document
/// provably intact (including in the service's own session view), and a
/// refused directory sync never flips a committed service write to failed
/// but does surface the degraded audit event.
///
/// ## The recorder seam
///
/// Each recorded step inspects the filesystem and encodes what it saw
/// (`temp=present|absent target=<the document's bytes>`), so the event
/// list proves WHERE in write → flush → sync file → rename → sync
/// directory each call ran; a step moved to the wrong side of the rename
/// changes at least one field. The `rename` line is DERIVED, not
/// injected: the recorder emits it when the candidate temp it saw
/// present at [AisetDurability.syncFile] has become the document by the
/// time [AisetDurability.syncDirectory] runs — the only OS operation
/// with that effect here. The unit test's recorder
/// (`_Recorder`) is private to that file and records the SAME
/// two-step state without the rename marker; this file reuses its
/// proven encoding discipline (verified equivalent against
/// `aiset_storage_io/test/durability_seam_test.dart`'s expectations, e.g.
/// `syncFile temp=present target="{ a: 1 }"` /
/// `syncDirectory temp=absent target="{ a: 2 }"`) and adds the
/// explicit marker because the task's ordering
/// claim names the rename itself.
///
/// ## Provenance of the encoded facts
///
/// Every machine pin below was read out of the running code by scratch
/// probes under `/tmp/dev-probe/` against this working
/// tree (2026-11-14, revision 7a7d6ef + the dirty stage-2E tree), not
/// guessed; nothing here depends on Python or `AISET_PYTHON_BASELINE`.
///
/// * `/tmp/dev-probe/probe_durability_service_order.dart`
///   (+ `.log`): the exact event lists the three service scenarios assert
///   (`CAS events=[syncFile temp=present target="{ a: 1 }", rename
///   target="{ a: 7 }", syncDirectory temp=absent target="{ a: 7 }"]`,
///   `syncFile-fail stored=false code=STORAGE_ERROR`, `leftoverTemps=[]`,
///   `dirFail stored=true ... audit=[durability_degraded]`), and the
///   default-seam capability note verbatim
///   (`NOTE >>>native_file: cross-process CAS under a sidecar lock;
///   …; durability: fsync of the candidate before the rename and
///   best-effort fsync of the parent directory after it<<<`, with
///   `DEFAULT IS FSYNC=true DIRSYNC=true`).
/// * `/tmp/dev-probe/probe_durability_bootstrap_create.dart`
///   (+ `.log`): the bootstrap create order
///   (`create events=[syncFile temp=present target=absent, rename
///   target="{ a: 1 }", syncDirectory temp=absent target="{ a: 1 }"]`,
///   `outcome=seeded`).
/// * The pinned revision tokens (`sha256:25396d60…` for
///   `{ a: 1 }`, `c07e4677…` for `{ a: 7 }`, `186c4c2e…` for
///   `{ a: 4 }`) are the core's `sourceRevisionOfBytes` over
///   those exact UTF-8 bytes, cross-checked against an independent
///   SHA-256 implementation (`python3 hashlib`) and
///   matching the probe's `CAS rev=` / `dirFail rev=` lines.
///
/// Hermetic: each scenario owns a `Directory.systemTemp` scratch
/// directory, removed on teardown.
library;


import 'dart:convert';
import 'dart:io';

import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_storage_io/aiset_storage_io.dart';
import 'package:test/test.dart';

const String documentId = 'cfg';
const String initialSource = '{ a: 1 }';
const String candidateSeven = '{ a: 7 }';
const String candidateFour = '{ a: 4 }';
const String revisionOne = 'sha256:25396d60b0788f6bfa81f1a215c087b9';
const String revisionSeven = 'sha256:c07e467750fe4f3a61b50cfcd2be40e8';
const String revisionFour = 'sha256:186c4c2e8ca827bcbb05b0b8f3f7321b';
const String defaultSeamNoteOnFsyncHost = 'native_file: cross-process CAS under a sidecar lock; '
    'isolates of one process must share one adapter per document; '
    'no change notifications, external edits are adopted by reread; '
    'durability: fsync of the candidate before the rename and best-effort '
    'fsync of the parent directory after it';
const String fsyncDurabilitySentence =
    'durability: fsync of the candidate before the rename and '
    'best-effort fsync of the parent directory after it';

void main() {
  group('commit ordering through the service pipeline', () {
    test('a service CAS commit orders syncFile -> rename -> syncDirectory '
        'around the candidate the pipeline built', () async {
      final harness = await _Harness.open(recorder: _Recorder());
      addTearDown(harness.close);
      harness.recorder!.reset();

      final result = await harness.set('7');
      expect(result.stored, isTrue, reason: '${result.failure}');
      expect(result.candidateText, equals(candidateSeven));
      expect(result.revision, equals(revisionSeven));

      expect(
        harness.recorder!.events,
        equals(const [
          'syncFile temp=present target="{ a: 1 }"',
          'rename target="{ a: 7 }"',
          'syncDirectory temp=absent target="{ a: 7 }"',
        ]),
        reason: 'a committed service write is durable exactly in this order '
            '(SPEC.md amendment 11)',
      );
      expect(harness.fileText, equals(candidateSeven));
      expect(harness.leftoverTemps(), isEmpty);
    });

    test('the service-level create (the bootstrap createIfAbsent) takes the '
        'same order over an absent document', () async {
      final dir = Directory.systemTemp.createTempSync('aiset_func_durability');
      addTearDown(() {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });
      final recorder = _Recorder();
      final storage = AisetNativeFileStorage(
        '${dir.path}/cfg.json5',
        settings: AisetNativeFileSettings(durability: recorder),
      );
      final result = await AisetBootstrap(
        source: AisetBootstrapSourceLocal(storage),
        documentId: documentId,
        principal: Principal.demo(),
        descriptorSource: _descriptor,
        seedText: initialSource,
      ).run();
      expect(result.outcome, equals(AisetBootstrapOutcome.seeded), reason: '${result.failure}');
      expect(
        recorder.events,
        equals(const [
          'syncFile temp=present target=absent',
          'rename target="{ a: 1 }"',
          'syncDirectory temp=absent target="{ a: 1 }"',
        ]),
      );
      expect(File('${dir.path}/cfg.json5').readAsStringSync(), equals(initialSource));
    });
  });

  group('failure at each commit point, as the service reports it', () {
    test('a refused syncFile refuses the service write; the previous '
        'document is provably intact', () async {
      final recorder = _Recorder();
      final harness = await _Harness.open(recorder: recorder);
      addTearDown(harness.close);
      final committed = await harness.set('7');
      expect(committed.stored, isTrue, reason: '${committed.failure}');

      recorder.fileFailure = 'reports failed';
      recorder.reset();
      final refused = await harness.set('9');

      expect(refused.stored, isFalse);
      expect(refused.failure!.code, equals(AisetErrorCode.storageError));
      expect(refused.failure!.detail, contains('not synchronized to storage'));
      expect(refused.applicationState, isNull);
      expect(refused.changedPaths, isEmpty);

      expect(harness.fileText, equals(candidateSeven));
      expect(await harness.revisionOfCurrentBytes(), equals(revisionSeven));
      expect(recorder.events,
          equals(const ['syncFile temp=present target="{ a: 7 }"']));
      expect(recorder.directoryCalls, 0);
      expect(harness.leftoverTemps(), isEmpty);
      final session = await harness.reload();
      expect(session.sourceText, equals(candidateSeven));
      expect(session.revisionPair.source, equals(revisionSeven));
    });

    test('a refused syncDirectory leaves the service commit standing and '
        'surfaces the degraded audit event', () async {
      final recorder = _Recorder();
      final harness = await _Harness.open(recorder: recorder);
      addTearDown(harness.close);
      await harness.set('7');

      recorder.directoryFailure = 'reports failed';
      recorder.reset();
      final result = await harness.set('4');

      expect(result.stored, isTrue, reason: '${result.failure}');
      expect(result.revision, equals(revisionFour));
      expect(harness.fileText, equals(candidateFour));
      final session = await harness.reload();
      expect(session.sourceText, equals(candidateFour));
      expect(
        recorder.events,
        equals(const [
          'syncFile temp=present target="{ a: 7 }"',
          'rename target="{ a: 4 }"',
          'syncDirectory temp=absent target="{ a: 4 }"',
        ]),
      );

      expect(harness.degradedEvents(), hasLength(1));
      final payload = harness.degradedEvents().single[1]! as Map<String, Object?>;
      expect(payload['step'], equals('syncDirectory'));
      expect(payload['mode'], equals(AisetDurabilityMode.failed.label));
      expect(harness.auditNames(), isNot(contains('write_retry')));
    });
  });

  group('the default seam on this host', () {
    test('the shipped seam reports fsynced and the capability note states '
        'the durability sentence verbatim', () async {
      expect(AisetDurability.defaultIsFsync, isTrue);
      expect(AisetDurability.directorySyncSupported, isTrue);

      final dir = Directory.systemTemp.createTempSync('aiset_func_durability');
      addTearDown(() {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });
      final storage = AisetNativeFileStorage('${dir.path}/cfg.json5');
      expect(storage.settings.durability, isNull);
      expect(storage.capabilities.note, equals(defaultSeamNoteOnFsyncHost));
      expect(storage.capabilities.note, contains(fsyncDurabilitySentence));

      final audit = <List<Object?>>[];
      final observed = AisetNativeFileStorage(
        '${dir.path}/cfg.json5',
        onAudit: (name, payload) => audit.add([name, payload]),
      );
      final created = await observed.createIfAbsent(initialSource);
      expect(created.status, equals(AisetCommitStatus.committed));
      expect(created.revision, equals(revisionOne));
      final committed = await observed.compareAndSwap(
          expectedRevision: revisionOne, sourceText: candidateSeven);
      expect(committed.status, equals(AisetCommitStatus.committed));
      expect(File('${dir.path}/cfg.json5').readAsBytesSync(), equals(utf8.encode(candidateSeven)));
      expect(audit, isEmpty);
    });
  });
}

const String _descriptor = '''
{ descriptor_version: "1.0", project: "functional-durability", config_version: "1",
  root: {
    type: "object",
    children: {
      a: { type: "int", minimum: 0, maximum: 100, apply: "reload" },
    },
  },
}
''';

class _Harness {
  _Harness._({
    required this.service,
    required this.directory,
    required this.file,
    required this.storage,
    required this.recorder,
    required this.audit,
  });

  static Future<_Harness> open({_Recorder? recorder}) async {
    final directory = Directory.systemTemp.createTempSync('aiset_func_durability');
    final file = File('${directory.path}/cfg.json5')..writeAsStringSync(initialSource);
    final audit = <List<Object?>>[];
    final storage = AisetNativeFileStorage(
      file.path,
      settings: AisetNativeFileSettings(durability: recorder),
      onAudit: (name, payload) => audit.add([name, payload]),
    );
    final service = AisetService()
      ..register(AisetDocumentRegistration(
        documentId: documentId,
        storage: storage,
        descriptorSource: _descriptor,
      ));
    final harness = _Harness._(
      service: service,
      directory: directory,
      file: file,
      storage: storage,
      recorder: recorder,
      audit: audit,
    );
    await harness.reload();
    return harness;
  }

  final AisetService service;
  final Directory directory;
  final File file;
  final AisetNativeFileStorage storage;
  final _Recorder? recorder;
  final List<List<Object?>> audit;

  String get fileText => file.readAsStringSync();

  Future<String> revisionOfCurrentBytes() => storage.revisionOfCurrentBytes();

  Future<AisetSnapshot> reload() => service.reread(documentId, principal: Principal.demo());

  Future<AisetWriteResult> set(String valueText) async {
    final pair = (await reload()).revisionPair;
    return service.applyOperations(
      documentId,
      [AisetOperation(kind: AisetOperationKind.set, path: '/a', valueText: valueText)],
      expected: pair,
      principal: Principal.demo(),
    );
  }

  List<String> leftoverTemps() => directory
      .listSync()
      .map((e) => e.path.split('/').last)
      .where((name) => name.startsWith('.') && name.endsWith('.tmp'))
      .toList();

  List<List<Object?>> degradedEvents() =>
      audit.where((event) => event[0] == 'durability_degraded').toList();

  List<String> auditNames() => [for (final event in audit) event[0]! as String];

  void close() {
    if (directory.existsSync()) directory.deleteSync(recursive: true);
  }
}

final class _Recorder implements AisetDurability {
  _Recorder();

  String? fileFailure;
  String? directoryFailure;
  final List<String> events = <String>[];
  int fileCalls = 0;
  int directoryCalls = 0;

  void reset() {
    events.clear();
    fileCalls = 0;
    directoryCalls = 0;
  }

  @override
  AisetDurabilityMode get guaranteedMode => AisetDurabilityMode.fsynced;

  @override
  AisetDurabilityResult syncFile(String path) {
    fileCalls++;
    final parent = File(path).parent;
    events.add('syncFile temp=present target=${_targetState(parent)}');
    if (fileFailure == 'throws') throw const FileSystemException('seam refuses to sync');
    if (fileFailure == 'reports failed') {
      return const AisetDurabilityResult(AisetDurabilityMode.failed, detail: 'refused by the seam');
    }
    return const AisetDurabilityResult(AisetDurabilityMode.fsynced);
  }

  @override
  AisetDurabilityResult syncDirectory(String path) {
    directoryCalls++;
    final parent = Directory(path);
    if (events.isNotEmpty &&
        events.last.startsWith('syncFile temp=present') &&
        !_tempPresent(parent)) {
      events.add('rename target=${_targetState(parent)}');
    }
    events.add(
        'syncDirectory temp=${_tempPresent(parent) ? 'present' : 'absent'} target=${_targetState(parent)}');
    if (directoryFailure == 'throws') {
      throw const FileSystemException('seam refuses to sync the directory');
    }
    if (directoryFailure == 'reports failed') {
      return const AisetDurabilityResult(
        AisetDurabilityMode.failed,
        detail: 'refused by the seam',
      );
    }
    return const AisetDurabilityResult(AisetDurabilityMode.fsynced);
  }

  String _targetState(Directory parent) {
    final document = File('${parent.path}/cfg.json5');
    if (!document.existsSync()) return 'absent';
    return '"${document.readAsStringSync()}"';
  }

  bool _tempPresent(Directory parent) {
    if (!parent.existsSync()) return false;
    return parent.listSync().any((entity) {
      final name = entity.path.split('/').last;
      return entity is File && name.startsWith('.') && name.endsWith('.tmp');
    });
  }
}
