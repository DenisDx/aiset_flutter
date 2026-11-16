import 'dart:io';

import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_storage_io/aiset_storage_io.dart';
import 'package:test/test.dart';

import 'test_utils/helpers.dart';

/// The durability seam of the native-file adapter
/// (`SPEC.md` amendment 11: a committed write leaves no half-state after
/// a power loss, and a missing capability is stated rather than
/// imitated).
///
/// What is provable without simulating a power cut is the
/// SEQUENCE. The recorder therefore does not merely note that a step
/// ran — each step inspects the filesystem and encodes what it saw into
/// the recorded event, so the list proves WHERE in
/// write → flush → sync file → rename → sync directory the call
/// happened. A step moved to the wrong side of the rename
/// changes the recorded string, and an exact-list comparison catches
/// that.
///
/// Both seam steps are set up AFTER any setup write, and the
/// failure knobs are mutable, so a test can commit normally and
/// then arrange the failure it wants to observe.
void main() {
  group('durability ordering', () {
    test('commit order: syncFile before the rename, syncDirectory after', () {
      final recorder = _Recorder();
      return run((dir) async {
        final storage = _storage(dir, recorder);
        await storage.createIfAbsent('{ a: 1 }');
        recorder.reset();

        final result = await storage.compareAndSwap(
          expectedRevision: currentRevision(dir),
          sourceText: '{ a: 2 }',
        );
        expect(result.status, AisetCommitStatus.committed);

        // Exactly two steps, in this order, each carrying the
        // filesystem state it observed.
        expect(
          recorder.events,
          equals(const [
            // The candidate is still the temp name and the
            // document still holds the PREVIOUS bytes.
            'syncFile temp=present target="{ a: 1 }"',
            // The candidate is gone (the rename consumed it) and
            // the document now holds the NEW bytes.
            'syncDirectory temp=absent target="{ a: 2 }"',
          ]),
          reason: 'the candidate must reach storage before the rename can '
              'make it the document, and the directory entry the rename created '
              'is synced afterwards',
        );
        expect(recorder.syncedContents, ['{ a: 2 }'],
            reason: 'syncFile ran over the candidate bytes, not over the '
                'bytes already at the target');
      });
    });

    test('createIfAbsent order: the same durability sequence as the CAS path', () {
      final recorder = _Recorder();
      return run((dir) async {
        final storage = _storage(dir, recorder);
        final result = await storage.createIfAbsent('{ a: 1 }');
        expect(result.status, AisetCommitStatus.committed);
        expect(
          recorder.events,
          equals(const [
            'syncFile temp=present target=absent',
            'syncDirectory temp=absent target="{ a: 1 }"',
          ]),
          reason: 'an initial create is the same atomic replace and must not '
              'be a less durable one',
        );
      });
    });

    test('every committed write path goes through the seam in order', () {
      final recorder = _Recorder();
      return run((dir) async {
        // Two adapters over one file: the recorder is
        // per-adapter (it lives on the settings), so the
        // observed writes are issued through `probed` and the
        // unobserved setup through `plain`.
        final plain = storageIn(dir);
        final probed = _storage(dir, recorder);
        await probed.createIfAbsent('{ a: 1 }');

        // The runtime restore (an invalid current file rewritten
        // with good text).
        const corrupt = '{ a: 2';
        await probed.compareAndSwap(
          expectedRevision: currentRevision(dir),
          sourceText: corrupt,
        );
        recorder.reset();
        final restored = await probed.restoreLastValidated(
          rejectedRevision: revisionOfBytes(utf8Bytes(corrupt)),
          goodText: '{ a: 3 }',
        );
        expect(restored.status, AisetCommitStatus.committed);
        expect(recorder.events, hasLength(2),
            reason: 'the restore is an atomic replace too, so it is exactly '
                'as durable as an ordinary commit');
        expect(recorder.events.first, startsWith('syncFile'));
        expect(recorder.events.last, startsWith('syncDirectory'));

        // A destructive rollback, which also ends in the
        // replace.
        plain.beginEditingSession();
        await plain.compareAndSwap(
          expectedRevision: currentRevision(dir),
          sourceText: '{ a: 9 }',
        );
        recorder.reset();
        await probed.restoreBackup(1);
        expect(recorder.events, equals(const [
          'syncFile temp=present target="{ a: 9 }"',
          'syncDirectory temp=absent target="{ a: 3 }"',
        ]), reason: 'the restored bytes are synced before the rename '
            'that installs them, like any other candidate');
      });
    });

    test('a rejected or dry write performs no durability step at all', () {
      final recorder = _Recorder();
      return run((dir) async {
        final storage = _storage(dir, recorder);
        await storage.createIfAbsent('{ a: 1 }');
        final revision = currentRevision(dir);
        recorder.reset();

        // Refused before the lock: a blank expectation.
        expect(
          (await storage.compareAndSwap(expectedRevision: '   ', sourceText: '{ a: 2 }')).status,
          AisetCommitStatus.rejected,
        );
        // Refused before the lock: an over-limit candidate.
        final tiny = storageIn(
          dir,
          settings: const AisetNativeFileSettings(limits: Limits(maxFileSize: 8)),
        );
        expect(
          (await tiny.compareAndSwap(expectedRevision: revision, sourceText: '{ a: 22222 }'))
              .status,
          AisetCommitStatus.rejected,
        );
        // Nothing written: a stale expectation.
        expect(
          (await storage.compareAndSwap(
            expectedRevision: 'sha256:000000000000000000000000000000000000000000000000000000000000000',
            sourceText: '{ a: 3 }',
          ))
              .status,
          AisetCommitStatus.revisionConflict,
        );
        // Nothing written: a converged create.
        expect((await storage.createIfAbsent('{ a: 4 }')).status,
            AisetCommitStatus.alreadyExists);

        expect(recorder.events, isEmpty,
            reason: 'a write that never lands must sync nothing: no '
                'half-state, and no stray fsync of a directory it did not change');
        expect(currentRevision(dir), revision, reason: 'the document is untouched');
        expect(_leftoverTemps(dir), isEmpty);
      });
    });
  });

  group('durability failure semantics', () {
    test('a syncFile failure refuses the commit and cleans the temp file', () {
      return run((dir) async {
        for (final shape in _Recorder.failureShapes) {
          final recorder = _Recorder();
          final storage = _storage(dir, recorder);
          await storage.createIfAbsent('{ a: 1 }');
          final before = currentRevision(dir);
          recorder.reset();
          recorder.fileFailure = shape;

          final result = await storage.compareAndSwap(
            expectedRevision: before,
            sourceText: '{ a: 2 }',
          );
          expect(result.status, AisetCommitStatus.rejected,
              reason: 'a $shape file sync means the candidate was never '
                  'synced and never renamed onto the target: the adapter can '
                  'PROVE nothing was written, so it answers with the '
                  'existing refusal class rather than inventing an outcome');
          expect(result.detail, contains('not synchronized to storage'));
          expect(result.detail, contains(shape == 'throws' ? 'syncFile threw' : 'refused by the seam'));
          expect(currentRevision(dir), before, reason: 'the previous document survives');
          expect(File('${dir.path}/cfg.json5').readAsStringSync(), '{ a: 1 }');
          expect(_leftoverTemps(dir), isEmpty,
              reason: 'the unsynchronized candidate is removed');
          expect(recorder.directoryCalls, 0,
              reason: 'a commit that never reached the rename must not sync '
                  'the directory as though it had');
        }
      });
    });

    test('a seam that can never sync refuses every create instead of faking durability', () {
      return run((dir) async {
        final recorder = _Recorder()..fileFailure = 'reports failed';
        final storage = _storage(dir, recorder);
        final result = await storage.createIfAbsent('{ a: 1 }');
        expect(result.status, AisetCommitStatus.rejected,
            reason: 'SPEC.md 11: a missing capability is never imitated by an '
                'empty success, and a commit built on bytes that '
                'cannot be synced is exactly that');
        expect(File('${dir.path}/cfg.json5').existsSync(), isFalse);
        expect(_leftoverTemps(dir), isEmpty);
      });
    });

    // The asymmetry, pinned for BOTH failure shapes: a file
    // sync failure (above) refuses, a directory sync failure does not.
    test('a syncDirectory failure never flips a committed write to failed', () {
      return run((dir) async {
        for (final shape in _Recorder.failureShapes) {
          final recorder = _Recorder();
          final storage = _storage(dir, recorder);
          await storage.createIfAbsent('{ a: 1 }');
          recorder.reset();
          recorder.directoryFailure = shape;

          final result = await storage.compareAndSwap(
            expectedRevision: currentRevision(dir),
            sourceText: '{ a: 2 }',
          );
          expect(result.status, AisetCommitStatus.committed,
              reason: 'a $shape directory sync happens after the rename: the '
                  'candidate IS the document by then, so calling the write '
                  'failed would invent the half-state the amendment forbids, '
                  'in the opposite direction');
          expect(result.revision, revisionOfBytes(utf8Bytes('{ a: 2 }')));
          expect(currentRevision(dir), result.revision,
              reason: 'the write really landed and reads back as committed');
          expect(recorder.fileCalls, 1);
          expect(recorder.directoryCalls, 1,
              reason: 'best effort still means attempted once, not skipped');
          expect(_leftoverTemps(dir), isEmpty);
        }
      });
    });

    test('a syncDirectory failure is reported to the audit sink, not swallowed', () {
      return run((dir) async {
        final audit = <List<Object?>>[];
        final recorder = _Recorder();
        final storage =
            _storage(dir, recorder, onAudit: (name, payload) => audit.add([name, payload]));
        await storage.createIfAbsent('{ a: 1 }');
        recorder.directoryFailure = 'throws';

        final result = await storage.compareAndSwap(
          expectedRevision: currentRevision(dir),
          sourceText: '{ a: 2 }',
        );
        expect(result.status, AisetCommitStatus.committed);
        final degraded = audit.where((e) => e[0] == 'durability_degraded').toList();
        expect(degraded, hasLength(1),
            reason: 'best effort must still be VISIBLE effort: the host learns '
                'that the rename itself may not survive a power loss');
        final payload = degraded.single[1]! as Map<String, Object?>;
        expect(payload['step'], 'syncDirectory');
        expect(payload['mode'], AisetDurabilityMode.failed.label);
        expect(audit.where((e) => e[0] == 'write_retry'), isEmpty,
            reason: 'a step that cannot change the outcome must not cause a retry, '
                'which would rewrite an already-committed document');
      });
    });
  });

  group('default seam on this host', () {
    test('the default seam is the FFI implementation and documents the mode it took', () {
      expect(AisetDurability.defaultInstance, isA<AisetPosixFfiDurability>());
      // The honest self-report. On this Linux container the libc
      // symbols resolve, so the mode is a real fsync; the expectation is
      // written against the platform instead of assuming it, which is
      // what makes the test a DOCUMENT of the degradation rule
      // rather than a tautology.
      final expected =
          Platform.isWindows ? AisetDurabilityMode.flushOnly : AisetDurabilityMode.fsynced;
      expect(AisetDurability.defaultInstance.guaranteedMode, expected,
          reason: 'the mode the default seam took on the test host');
      expect(AisetDurability.defaultIsFsync, expected == AisetDurabilityMode.fsynced);
      expect(AisetDurability.directorySyncSupported, isNot(Platform.isWindows));
    });

    test('the default seam really syncs a file and a directory by path', () {
      return run((dir) async {
        final durability = AisetDurability.defaultInstance;
        final file = File('${dir.path}/target.txt')..writeAsStringSync('payload');
        expect(durability.syncFile(file.path).mode, AisetDurabilityMode.fsynced,
            reason: 'fsync of a regular file opened by path');
        expect(durability.syncDirectory(dir.path).mode, AisetDurabilityMode.fsynced,
            reason: 'fsync of a directory opened by path, which is what makes '
                'the rename durable');
      });
    });

    test('the default seam reports a refusal instead of throwing or faking success', () {
      return run((dir) async {
        final result = AisetDurability.defaultInstance.syncFile('${dir.path}/never-created');
        expect(result.mode, AisetDurabilityMode.failed);
        expect(result.detail, contains('open failed'),
            reason: 'the detail names the failing call and carries the errno');
        expect(
          AisetDurability.defaultInstance.syncFile('${dir.path}/a\u{1F4C1}b').mode,
          anyOf(AisetDurabilityMode.failed, AisetDurabilityMode.fsynced),
          reason: 'a non-ASCII name is encoded, not crashed on',
        );
      });
    });

    test('the adapter works with no seam injected and states its durability', () {
      return run((dir) async {
        final storage = storageIn(dir); // the plain, backward-compatible construction
        expect(storage.settings.durability, isNull);
        expect(storage.capabilities.note, contains('durability:'));
        expect(
          storage.capabilities.note,
          contains(AisetDurability.defaultInstance.guaranteedMode == AisetDurabilityMode.fsynced
              ? 'fsync of the candidate before the rename'
              : 'buffer flush only'),
          reason: 'the note states the durability the seam actually provides on '
              'this platform',
        );
        final created = await storage.createIfAbsent('{ a: 1 }');
        expect(created.status, AisetCommitStatus.committed);
        final committed = await storage.compareAndSwap(
          expectedRevision: created.revision!,
          sourceText: '{ a: 2 }',
        );
        expect(committed.status, AisetCommitStatus.committed);
        expect((await storage.read()).sourceText, '{ a: 2 }');
        expect(_leftoverTemps(dir), isEmpty);
      });
    });

    test('an injected seam changes the declared note, so the note is never a lie', () {
      return run((dir) async {
        // The recorder's declared guarantee is
        // `flush_only` (it notes calls and syncs nothing), which is
        // exactly the case this asserts: the note follows the
        // seam rather than the platform.
        final flushOnly = _storage(dir, _Recorder());
        expect(flushOnly.capabilities.note, contains('buffer flush only'));
        expect(flushOnly.capabilities.note, isNot(contains('fsync of the candidate')));

        final refusing = _storage(dir, _Recorder(guaranteed: AisetDurabilityMode.failed));
        expect(refusing.capabilities.note, contains('NONE'));
      });
    });

    test('a symlinked parent directory keeps full fsync durability', () async {
      // The `O_NOFOLLOW` decision, pinned against the
      // real deployment shape: `O_NOFOLLOW` applies to the LAST
      // path component only (verified by probe), so the candidate
      // file syncs fine through a symlinked parent, while
      // the parent itself must be FOLLOWED or every
      // rename in such a directory silently loses its directory sync.
      // `symlinksAllowed` defaults to true, so this is a supported
      // configuration and not an exotic one.
      if (Platform.isWindows) return; // POSIX symlinks; the flag class is the point.
      await run((dir) async {
        final real = Directory('${dir.path}/real')..createSync();
        final link = Directory('${dir.path}/link');
        Link(link.path).createSync(real.path);

        // The runtime behavior, asserted directly: a
        // uniform `O_NOFOLLOW` (the obvious-looking choice) makes the
        // parent sync return `ELOOP`, which the
        // adapter would swallow as best-effort noise while every
        // rename in such a directory quietly lost its
        // directory durability.
        expect(AisetDurability.defaultInstance.syncDirectory(link.path).mode,
            AisetDurabilityMode.fsynced,
            reason: 'fsync of a symlinked directory must follow the link');

        final storage = storageIn(link);
        expect(storage.capabilities.note, contains('fsync of the candidate'),
            reason: 'a symlinked parent must not degrade the declared '
                'durability of the default seam');

        // And through the adapter: a commit into a symlinked
        // directory must not report a degraded
        // directory sync, which is what a uniform
        // `O_NOFOLLOW` would do.
        final audit = <String>[];
        final observed = storageIn(
          link,
          onAudit: (name, payload) => audit.add(name),
        );
        final created = await observed.createIfAbsent('{ a: 1 }');
        expect(created.status, AisetCommitStatus.committed);
        expect(audit, isEmpty, reason: 'no durability degradation on this path');
        expect(storage.capabilities.note, contains('best-effort fsync of the parent directory'));
        final committed = await observed.compareAndSwap(
          expectedRevision: created.revision!,
          sourceText: '{ a: 2 }',
        );
        expect(committed.status, AisetCommitStatus.committed);
        expect(audit, isEmpty);
        // The bytes are where the rename put them, i.e. in the
        // directory the symlink resolves to.
        expect(File('${real.path}/cfg.json5').readAsStringSync(), '{ a: 2 }');
        expect((await storage.read()).sourceText, '{ a: 2 }');
      });
    });

    test('the file step refuses a path `open` cannot name', () async {
      await run((dir) async {
        // An embedded NUL terminates the C string, so opening it
        // would silently sync a DIFFERENT, shorter
        // path. dart:io cannot create such a file either, so a
        // refusal here costs nothing real.
        final nul = '${dir.path}/bad\u0000name';
        final result = AisetDurability.defaultInstance.syncFile(nul);
        expect(result.mode, AisetDurabilityMode.failed);
        expect(result.detail, contains('cannot be encoded'));
      });
    });

    test('a path dart:io normalized still resolves to the same inode', () async {
      // `dart:io` writes a lone surrogate in a name out as
      // U+FFFD (verified by probe), so the seam must use the same
      // codec: a strict UTF-8 encoder would reject the string
      // and refuse a commit the runtime had just performed
      // successfully.
      const weird = 'lone\uD800tail';
      await run((dir) async {
        final file = File('${dir.path}/$weird.json5')..writeAsStringSync('{ a: 1 }');
        // The seam-level claim only. The full commit path
        // cannot be exercised with this name on this
        // SDK: `File.rename` itself throws for a lone surrogate
        // (verified by executed probe), which is a pre-existing
        // `dart:io` limitation entirely outside the durability seam.
        expect(AisetDurability.defaultInstance.syncFile(file.path).mode,
            AisetDurabilityMode.fsynced,
            reason: 'the seam encoder matches the runtime path codec, so '
                'it opens the inode dart:io actually created');
      });
    });

    test('the file step refuses a symlink planted at the candidate name', () async {
      // The other half of the same decision: the temp
      // name is predictable, so a symlink there is an
      // attack surface. Syncing through it would sync some other
      // inode while claiming the candidate reached storage, so
      // the step reports a refusal and the commit is refused with it.
      if (Platform.isWindows) return; // POSIX symlinks; the flag class is the point.
      await run((dir) async {
        final durability = AisetDurability.defaultInstance;
        final victim = File('${dir.path}/victim.txt')..writeAsStringSync('somebody else');
        final planted = '${dir.path}/.cfg.json5.1.1.tmp';
        Link(planted).createSync(victim.path);
        expect(durability.syncFile(planted).mode, AisetDurabilityMode.failed,
            reason: 'O_NOFOLLOW: the candidate itself is never followed');
        // The real file at that path still syncs, so the
        // refusal is about the symlink and not about the name shape.
        expect(durability.syncFile(victim.path).mode, AisetDurabilityMode.fsynced);
      });
    });
  });
}

/// The adapter under test, with [recorder] as its durability seam.
AisetNativeFileStorage _storage(
  Directory dir,
  AisetDurability recorder, {
  void Function(String event, Map<String, Object?> payload)? onAudit,
}) =>
    storageIn(
      dir,
      settings: AisetNativeFileSettings(durability: recorder),
      onAudit: onAudit,
    );

/// Temp candidates left behind in [dir]: a rejected or failed
/// commit must leave none.
List<String> _leftoverTemps(Directory dir) => fileNames(dir)
    .where((name) => name.startsWith('.') && name.endsWith('.tmp'))
    .toList();

/// The durability seam the tests inject. It records the ORDER of the
/// two steps plus what the filesystem looked like when each ran, and can
/// be made to fail either step in either of the two shapes the contract
/// allows (report [AisetDurabilityMode.failed], or throw).
final class _Recorder implements AisetDurability {
  /// Builds a working recorder; the failure knobs are set afterwards so
  /// a test can commit normally first.
  _Recorder({this.guaranteed = AisetDurabilityMode.flushOnly});

  /// The two shapes one step can fail in. Every durability failure
  /// expectation is run over both, so neither failure path is
  /// asserted for only the shape the author happened to think of.
  static const List<String> failureShapes = ['reports failed', 'throws'];

  /// What this recorder declares it guarantees. A recorder declares
  /// `flush_only` because it notes calls and syncs nothing; a test
  /// may declare `failed` to check that the adapter's note
  /// follows the seam instead of the platform.
  final AisetDurabilityMode guaranteed;

  /// How [syncFile] fails: `null`, `'reports failed'` or `'throws'`.
  String? fileFailure;

  /// How [syncDirectory] fails: `null`, `'reports failed'` or `'throws'`.
  String? directoryFailure;

  /// The ordered log: one entry per step, encoding the observed state.
  final List<String> events = [];

  /// The bytes each [syncFile] call saw at the candidate path.
  final List<String> syncedContents = [];

  /// How many times each step ran, independent of the shared [events].
  int fileCalls = 0;
  int directoryCalls = 0;

  /// Clears the log so a test can look at one commit in isolation.
  void reset() {
    events.clear();
    syncedContents.clear();
    fileCalls = 0;
    directoryCalls = 0;
  }

  /// What this fake promises, which is not what one
  /// call reports: the per-step result answers "did this step
  /// fail?", [guaranteedMode] answers "what does this implementation
  /// guarantee?". A recorder notes calls and syncs nothing, so it
  /// declares `flush_only` while its steps report success —
  /// which is what lets the ordering tests exercise the commit
  /// path at all.
  @override
  AisetDurabilityMode get guaranteedMode => guaranteed;

  @override
  AisetDurabilityResult syncFile(String path) {
    fileCalls++;
    events.add('syncFile ${_stateOf(path, isTemp: true)}');
    try {
      syncedContents.add(File(path).readAsStringSync());
    } on FileSystemException {
      syncedContents.add('<unreadable>');
    }
    if (fileFailure == 'throws') throw const FileSystemException('seam refuses to sync');
    if (fileFailure == 'reports failed') {
      return const AisetDurabilityResult(
        AisetDurabilityMode.failed,
        detail: 'refused by the seam',
      );
    }
    return const AisetDurabilityResult(AisetDurabilityMode.fsynced);
  }

  @override
  AisetDurabilityResult syncDirectory(String path) {
    directoryCalls++;
    events.add('syncDirectory ${_stateOf(path, isTemp: false)}');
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

  /// `temp=<present|absent> target=<absent|"the document's bytes">` as
  /// seen from inside the step — the ordering proof.
  ///
  /// Two independent facts about the rename fix the sequence, without the
  /// recorder having to know that a rename exists:
  ///
  /// * the candidate is named `.tmp` until the rename consumes
  ///   it, so `syncFile` sees `temp=present` and `syncDirectory`
  ///   sees `temp=absent` — the directory step cannot have
  ///   run before the file step was renamed away;
  /// * on the CAS path the document still holds the PREVIOUS
  ///   bytes when `syncFile` runs and the NEW ones when
  ///   `syncDirectory` runs, so the recorded text
  ///   itself shows the commit became visible strictly
  ///   between the two syncs.
  ///
  /// A step moved to the wrong side of the rename changes at
  /// least one of the two fields.
  String _stateOf(String path, {required bool isTemp}) {
    // [path] is the candidate file for `syncFile` and the parent
    // directory for `syncDirectory`; the document is the sibling either way.
    final directory = isTemp ? File(path).parent : Directory(path);
    final document = File('${directory.path}/cfg.json5');
    final temp = _tempIn(directory);
    final target = document.existsSync() ? '"${document.readAsStringSync()}"' : 'absent';
    return 'temp=${temp == null ? 'absent' : 'present'} target=$target';
  }

  File? _tempIn(Directory directory) {
    if (!directory.existsSync()) return null;
    for (final entity in directory.listSync()) {
      final name = entity.path.split('/').last;
      if (entity is File && name.startsWith('.') && name.endsWith('.tmp')) return entity;
    }
    return null;
  }
}
