import 'dart:io';

import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_storage_io/aiset_storage_io.dart';
import 'package:test/test.dart';

import 'test_utils/helpers.dart';

/// The conditional-write contract of `SPEC.md` amendments 8 and 10
/// at the port boundary: the outcome classes, the untouched
/// file on every refusal, and the two-process race proof that
/// makes `conditionalWrite: true` honest. The same file
/// pins the port's initial create (`createIfAbsent`,
/// amendment 11) including its own two-process race proof.
///
/// Baseline facts baked in (verified by execution during slice 2E-a;
/// the commands and outputs are in the slice report):
///
/// * `Store.write(expected_revision=stale)` re-reads UNDER THE LOCK,
///   raises, and writes nothing; the file keeps its bytes. The
///   baseline's own service `set()` likewise does
///   `with store.lock(): read; compare; write_locked` — check and
///   replace in ONE lock acquisition, the ordering this adapter
///   reproduces.
/// * A matching expected revision commits and the reported revision is
///   the hash of the new bytes.
/// * `read_bytes` of an absent file raises ("does not exist") —
///   absence is never an empty document, and it is a different class
///   from a read that failed.
void main() {
  late Directory dir;
  late File file;
  late AisetNativeFileStorage storage;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('aiset_io_cas');
    file = File('${dir.path}/cfg.json5')..writeAsStringSync('{ a: 1 }');
    storage = storageIn(dir);
  });

  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  group('CAS success', () {
    test('a matching revision commits and reports the new revision', () async {
      final stored = await storage.read();
      final result = await storage.compareAndSwap(
        expectedRevision: stored.revision,
        sourceText: '{ a: 2 }',
      );
      expect(result.status, AisetCommitStatus.committed);
      expect(result.isCommitted, isTrue);
      expect(result.revision, revisionOfBytes(utf8Bytes('{ a: 2 }')));
      expect(file.readAsStringSync(), '{ a: 2 }');
    });

    test('the revision the commit reports is what the next read returns', () async {
      final stored = await storage.read();
      final result = await storage.compareAndSwap(
          expectedRevision: stored.revision, sourceText: '{ a: 3 } // now');
      expect(result.status, AisetCommitStatus.committed);
      final again = await storage.read();
      expect(again.revision, result.revision);
      expect(again.sourceText, '{ a: 3 } // now');
    });
  });

  group('stale revision is refused with the file untouched', () {
    test('a wrong expected revision answers revisionConflict', () async {
      final before = file.readAsBytesSync();
      final result = await storage.compareAndSwap(
        expectedRevision: 'sha256:${'0' * 32}',
        sourceText: '{ a: 99 }',
      );
      expect(result.status, AisetCommitStatus.revisionConflict);
      expect(result.isCommitted, isFalse);
      expect(result.revision, revisionOfBytes(before),
          reason: 'the conflict names the revision actually stored');
      expect(file.readAsBytesSync(), before, reason: 'a refusal writes zero bytes');
    });

    test('the PREVIOUS revision is stale once a commit landed', () async {
      final first = await storage.read();
      final second = await storage.compareAndSwap(
          expectedRevision: first.revision, sourceText: '{ a: 2 }');
      expect(second.status, AisetCommitStatus.committed);
      final stale = await storage.compareAndSwap(
          expectedRevision: first.revision, sourceText: '{ a: 3 }');
      expect(stale.status, AisetCommitStatus.revisionConflict);
      expect(stale.revision, second.revision);
      expect(file.readAsStringSync(), '{ a: 2 }');
    });

    test('a foreign edit makes the client revision stale', () async {
      final stored = await storage.read();
      // A writer outside the adapter: the
      // two-controllers-on-one-file case of SPEC.md amendment 8.
      file.writeAsStringSync('{ a: 7 } // foreign');
      final result = await storage.compareAndSwap(
          expectedRevision: stored.revision, sourceText: '{ a: 8 }');
      expect(result.status, AisetCommitStatus.revisionConflict);
      expect(file.readAsStringSync(), '{ a: 7 } // foreign',
          reason: 'the foreign bytes are never bulldozed');
    });
  });

  group('rejected paths never touch the file', () {
    test('a blank expected revision is rejected before any I/O', () async {
      final before = file.readAsBytesSync();
      for (final blank in ['', '   ', '\t\n']) {
        final result = await storage.compareAndSwap(
          expectedRevision: blank,
          sourceText: '{ a: 42 }',
        );
        expect(result.status, AisetCommitStatus.rejected, reason: blank.codeUnits.toString());
        expect(result.detail, isNotEmpty);
      }
      expect(file.readAsBytesSync(), before);
      expect(fileNames(dir), isNot(contains('cfg.json5.back')),
          reason: 'a rejected CAS does not even rotate the chain');
    });

    test('an oversized candidate is rejected and the file survives', () async {
      final tiny = storageIn(
        dir,
        settings: const AisetNativeFileSettings(limits: Limits(maxFileSize: 32)),
      );
      final stored = await tiny.read();
      final result = await tiny.compareAndSwap(
        expectedRevision: stored.revision,
        sourceText: 'x' * 1000,
      );
      expect(result.status, AisetCommitStatus.rejected);
      expect(result.detail, contains('32'));
      expect(file.readAsBytesSync(), utf8Bytes('{ a: 1 }'),
          reason: 'a quota refusal MUST NOT damage the previous version');
    });

    test('a dry run through the pipeline leaves the file byte-for-byte unchanged', () async {
      final service = AisetService();
      service.register(AisetDocumentRegistration(
        documentId: 'cfg',
        storage: storageIn(dir),
        descriptorSource: testDescriptorSource,
      ));
      final before = file.readAsBytesSync();
      final pair = await service.revisionPair('cfg', principal: Principal.demo());
      final result = await service.setValue('cfg', '/a', '5',
          expected: pair, principal: Principal.demo(), dryRun: true);
      expect(result.stored, isFalse);
      expect(result.candidateText, isNotNull, reason: 'a dry run answers the candidate');
      expect(file.readAsBytesSync(), before);
      expect(fileNames(dir), isNot(contains('cfg.json5.back')));
    });
  });

  group('the absent-document create is not smuggled through CAS', () {
    test('a create attempt against a missing file conflicts', () async {
      file.deleteSync();
      final result = await storage.compareAndSwap(
        expectedRevision: 'sha256:${'0' * 32}',
        sourceText: '{ a: 1 }',
      );
      expect(result.status, AisetCommitStatus.revisionConflict);
      expect(result.detail, contains('initial create'));
      expect(file.existsSync(), isFalse, reason: 'no accidental create');
    });
  });

  group('createIfAbsent: the port member for the initial create', () {
    test('create over an absent file commits the bytes verbatim',
        () async {
      file.deleteSync();
      const initial = '{ a: 1 } // seeded';
      final result = await storage.createIfAbsent(initial);
      expect(result.status, AisetCommitStatus.committed);
      expect(result.revision, revisionOfBytes(utf8Bytes(initial)));
      expect(file.readAsStringSync(), initial);
      final stored = await storage.read();
      expect(stored.sourceText, initial);
      expect(stored.revision, result.revision,
          reason: 'the create reports the revision the next read reports');
    });

    test('create over an existing file answers alreadyExists with the '
        'EXISTING revision and writes nothing', () async {
      final existing = revisionOfBytes(file.readAsBytesSync());
      final result = await storage.createIfAbsent('{ a: 999 }');
      expect(result.status, AisetCommitStatus.alreadyExists);
      expect(result.revision, existing,
          reason: 'the loser converges on the winner: the create answers '
              'the revision already stored, not its own candidate');
      expect(result.isCommitted, isFalse);
      expect(file.readAsStringSync(), '{ a: 1 }', reason: 'a create never overwrites');
      expect(fileNames(dir), isNot(contains('cfg.json5.back')),
          reason: 'an initial create rotates no backup slot');
    });

    test('create then create answers committed then alreadyExists', () async {
      file.deleteSync();
      final first = await storage.createIfAbsent('{ a: 1 }');
      final second = await storage.createIfAbsent('{ a: 2 }');
      expect(first.status, AisetCommitStatus.committed);
      expect(second.status, AisetCommitStatus.alreadyExists);
      expect(second.revision, first.revision);
      expect(file.readAsStringSync(), '{ a: 1 }');
    });

    test('a create still leaves an ordinary CAS working normally', () async {
      // The two port members stay independent: after the
      // create established a revision, a stale CAS is refused and a
      // fresh one commits.
      file.deleteSync();
      final created = await storage.createIfAbsent('{ a: 1 }');
      final stale = await storage.compareAndSwap(
          expectedRevision: 'sha256:${'0' * 32}', sourceText: '{ a: 2 }');
      expect(stale.status, AisetCommitStatus.revisionConflict);
      expect(stale.revision, created.revision);
      final fresh = await storage.compareAndSwap(
          expectedRevision: created.revision!, sourceText: '{ a: 3 }');
      expect(fresh.status, AisetCommitStatus.committed);
      expect(file.readAsStringSync(), '{ a: 3 }');
    });

    test('an over-limit initial text is rejected and creates nothing',
        () async {
      file.deleteSync();
      final tiny = storageIn(
        dir,
        settings: const AisetNativeFileSettings(limits: Limits(maxFileSize: 16)),
      );
      final result = await tiny.createIfAbsent('y' * 200);
      expect(result.status, AisetCommitStatus.rejected);
      expect(result.detail, contains('16'));
      expect(file.existsSync(), isFalse,
          reason: 'the refusal happens before the lock and the file');
    });

    test('create over a directory at the document path is STORAGE_ERROR',
        () async {
      // Absence means ENOENT and nothing else: a path that exists but
      // cannot be read is a storage failure, so a seed
      // cannot bulldoze it (SPEC.md 11, STO-05).
      file.deleteSync();
      Directory('${dir.path}/cfg.json5').createSync();
      final failure = await captureError(storage.createIfAbsent('{ a: 1 }'));
      expect(failure, isA<AisetFailure>());
      expect((failure! as AisetFailure).code, AisetErrorCode.storageError);
      expect(Directory('${dir.path}/cfg.json5').existsSync(), isTrue);
    });
  });

  group('two-process race: the proof behind conditionalWrite: true', () {
    test('concurrent processes: exactly one commit per revision', () async {
      const candidateA = '{ a: 11 } // A';
      const candidateB = '{ a: 222 } // B';
      final outcomes = await raceWorkers(dir, {'A': candidateA, 'B': candidateB},
          gateFile: '${dir.path}/gate');
      for (final outcome in outcomes) {
        expect(outcome.exitCode, 0, reason: '$outcome');
      }
      // The handshake proves both read the same revision
      // before either was released.
      expect(outcomes.map((o) => o.readRevision).toSet(), hasLength(1),
          reason: 'both workers must have read the same revision: $outcomes');
      expect(outcomes.map((o) => o.status), containsAll(['committed', 'revisionConflict']),
          reason: '$outcomes');
      expect(outcomes.where((o) => o.status == 'committed'), hasLength(1),
          reason: 'at most one CAS lands per revision: $outcomes');
      final finalText = file.readAsStringSync();
      expect([candidateA, candidateB], contains(finalText),
          reason: 'the stored text is one complete candidate, not a mix');
    });

    test('10 x 2 processes: no lost update and no torn file', () async {
      // Repeating the race catches the narrow window where a lock
      // handoff could let two writers both pass the revision check.
      const candidateA = '{ a: 100 } // round-A';
      const candidateB = '{ a: 200 } // round-B';
      for (var round = 0; round < 10; round++) {
        file.writeAsStringSync('{ a: 1 }');
        final outcomes = await raceWorkers(dir, {'A': candidateA, 'B': candidateB},
            gateFile: '${dir.path}/gate.$round');
        expect(outcomes.where((o) => o.status == 'committed'), hasLength(1),
            reason: 'round $round: $outcomes');
        expect(outcomes.where((o) => o.status == 'revisionConflict'), hasLength(1),
            reason: 'round $round: $outcomes');
        expect([candidateA, candidateB], contains(file.readAsStringSync()),
            reason: 'round $round stored a torn or mixed file');
      }
    });

    test('a reader never observes a half-written document', () async {
      // A separate process loops whole-file reads and verifies
      // after EVERY read that the content is one whole document of
      // the agreed family; this process commits 40
      // differently-sized documents. With the
      // temp-file-plus-rename replace a reader sees only the old or
      // the new bytes — never a prefix, a suffix or a mix.
      file.writeAsStringSync('SEED');
      const total = 40;
      final finalCandidate = 'x' * (1000 + total * 37);
      final watcher = await LiveWorker.start(['watch', dir.path, finalCandidate]);
      expect(await watcher.nextLine(), 'READY', reason: 'the reader is live before writes');

      var revision = revisionOfBytes(utf8Bytes('SEED'));
      for (var i = 1; i <= total; i++) {
        final candidate = 'x' * (1000 + i * 37);
        final result =
            await storage.compareAndSwap(expectedRevision: revision, sourceText: candidate);
        expect(result.status, AisetCommitStatus.committed, reason: 'write $i: $result');
        revision = result.revision!;
      }
      final result = await watcher.finish();
      final last = result.lines.last;
      expect(last, startsWith('DONE'),
          reason: 'the watcher reported a problem: ${result.lines} / ${result.stderr}');
      expect(int.parse(last.split(' ').last), greaterThanOrEqualTo(total),
          reason: 'the reader must have observed the intermediate revisions');
    });
  });

  group('two-process create race: the proof behind createIfAbsent', () {
    test('concurrent processes: exactly one create commits and the '
        'other converges on the existing revision', () async {
      // Two first launches of the same document, two
      // PROCESSES, one absent file. The port promises
      // convergence: one committed, one alreadyExists
      // carrying the winner's revision, and the file holds
      // exactly ONE complete document.
      const candidateA = '{ a: 11 } // created-A';
      const candidateB = '{ a: 222 } // created-B';
      file.deleteSync();
      final outcomes = await raceWorkers(
        dir,
        {'A': candidateA, 'B': candidateB},
        gateFile: '${dir.path}/gate.create',
        mode: 'race-create',
      );
      for (final outcome in outcomes) {
        expect(outcome.exitCode, 0, reason: '$outcome');
        // Both processes attempted the create from absence — the
        // premise of the race, announced at the door. The
        // atomicity itself is the adapter's check inside its own
        // sidecar lock, which is what the outcome proves.
        expect(outcome.readRevision, 'absent', reason: '$outcome');
      }
      final committed =
          outcomes.where((o) => o.status == 'committed').toList();
      final existing =
          outcomes.where((o) => o.status == 'alreadyExists').toList();
      expect(committed, hasLength(1),
          reason: 'exactly one create lands: $outcomes');
      expect(existing, hasLength(1),
          reason: 'the other process converges instead of clobbering: $outcomes');

      // The loser is handed the winner's revision, and both agree on
      // the bytes that are now on disk.
      expect([candidateA, candidateB], contains(file.readAsStringSync()),
          reason: 'the file holds exactly one complete document, not a mix');
      final winnerRevision = revisionOfBytes(file.readAsBytesSync());
      expect(existing.single.reportedRevision, winnerRevision,
          reason: 'the alreadyExists outcome carries the EXISTING revision');
      expect(committed.single.reportedRevision, winnerRevision,
          reason: 'both callers end up on the same token');
      expect(fileNames(dir), isNot(contains('cfg.json5.back')),
          reason: 'the create rotated no backup slot');
    });

    test('5 x 2 processes: no double create and no torn file', () async {
      // Repeating the race catches the narrow window where a lock
      // handoff could let both creators pass the absence check.
      const candidateA = '{ a: 100 } // round-A';
      const candidateB = '{ a: 200 } // round-B';
      for (var round = 0; round < 5; round++) {
        if (file.existsSync()) file.deleteSync();
        final outcomes = await raceWorkers(
          dir,
          {'A': candidateA, 'B': candidateB},
          gateFile: '${dir.path}/gate.create.$round',
          mode: 'race-create',
        );
        expect(outcomes.where((o) => o.status == 'committed'), hasLength(1),
            reason: 'round $round: $outcomes');
        expect(outcomes.where((o) => o.status == 'alreadyExists'), hasLength(1),
            reason: 'round $round: $outcomes');
        expect([candidateA, candidateB], contains(file.readAsStringSync()),
            reason: 'round $round stored a torn or mixed file');
      }
    });
  });
}
