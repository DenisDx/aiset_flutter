import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_storage_io/aiset_storage_io.dart';
import 'package:test/test.dart';

import 'test_utils/helpers.dart';

/// The opaque byte port of the native-file adapter (phase **P2**,
/// `spec_aiset_extensions.md` A-P6).
///
/// The promise under test is one sentence: the file's bytes are
/// the document's bytes. That is structural here — the opaque path
/// reuses the text path's [_casLocked]/[_createIfAbsentLocked]
/// critical sections, whose arguments were already raw bytes, and
/// adds no codec. So the interesting cases are the ones where a codec
/// WOULD have been inserted: bytes that are not valid UTF-8,
/// a byte order mark that must not be stripped, and a
/// refused write that must leave the file whole.
///
/// The companion claims are the ones the adapter makes for its text
/// documents and re-makes for bytes: the same quota, the same
/// revision protocol, and the same lock, so a
/// host can run a text document and a vault side by side on one
/// file's guarantees.
///
/// Hermetic: a real temporary directory, no fixture file,
/// no Python clone, no `AISET_PYTHON_BASELINE`.
void main() {
  /// Bytes no UTF-8 decoder accepts: an over-long
  /// sequence, a lone continuation byte, a surrogate pair and a
  /// truncated head. Exactly the shape of an encrypted blob.
  final List<int> undecodable = Uint8List.fromList(<int>[
    0x00,
    0xff,
    0xfe,
    0x80,
    0xc3,
    0x28,
    0xa0,
    0xed,
    0xa0,
    0x80,
    0xf0,
    0x9f,
    0x41,
  ]);

  group('P2: opaque native byte exactness', () {
    test(
      'undecodable bytes are written and read back unchanged',
      () => run((dir) async {
        final storage = storageIn(dir, name: 'vault.bin');
        final created = await storage.createIfAbsentBytes(undecodable);
        expect(created.isCommitted, isTrue);

        // The file itself, not the adapter's view of it: a codec on
        // the write path would show up here first.
        expect(
          File('${dir.path}/vault.bin').readAsBytesSync(),
          undecodable,
          reason: 'the bytes on disk are the bytes that were handed in',
        );

        final document = await storage.readBytes();
        expect(document.bytes, undecodable);
        expect(document.revision, revisionOfBytes(undecodable));
        expect(document.metadata['storage'], 'native_file');
      }),
    );

    test(
      'the text port still refuses those bytes, so the two paths differ',
      () => run((dir) async {
        // The other half of the byte-exactness claim: the opaque
        // read is NOT the text read with a lenient decoder. The
        // text port keeps its A44 `STORAGE_ERROR`, which is
        // precisely why an opaque document must not be read
        // through it.
        final storage = storageIn(dir, name: 'vault.bin');
        await storage.createIfAbsentBytes(undecodable);
        final failure = await captureError(storage.read());
        expect(failure, isA<AisetFailure>());
        expect((failure as AisetFailure).code, AisetErrorCode.storageError);
        expect(
          (await storage.readBytes()).bytes,
          undecodable,
          reason: 'the byte port reads the same file with no complaint',
        );
      }),
    );

    test(
      'a byte order mark is data, not a marker to strip',
      () => run((dir) async {
        // The text path strips and re-adds the mark
        // (A42); an opaque body must keep whatever bytes it
        // holds, including a leading mark or a trailing one.
        final withMark = Uint8List.fromList(<int>[
          0xef,
          0xbb,
          0xbf,
          ...undecodable,
        ]);
        final storage = storageIn(dir, name: 'vault.bin');
        await storage.createIfAbsentBytes(withMark);
        expect(File('${dir.path}/vault.bin').readAsBytesSync(), withMark);
        final document = await storage.readBytes();
        expect(document.bytes, withMark);
        expect(
          document.revision,
          revisionOfBytes(withMark),
          reason: 'the mark is part of the hashed bytes, as for text',
        );
      }),
    );

    test(
      'a replacement round-trips byte for byte through a real file',
      () => run((dir) async {
        final storage = storageIn(dir, name: 'vault.bin');
        await storage.createIfAbsentBytes(undecodable);
        final first = await storage.readBytes();
        final replacement = Uint8List.fromList(
          List<int>.generate(512, (i) => (i * 37 + 211) & 0xff),
        );
        final committed = await storage.compareAndSwapBytes(
          expectedRevision: first.revision,
          bytes: replacement,
        );
        expect(committed.status, AisetCommitStatus.committed);
        expect(committed.revision, revisionOfBytes(replacement));
        expect(File('${dir.path}/vault.bin').readAsBytesSync(), replacement);

        // And it survives a fresh adapter: what is on
        // the disk is the document, not a cache.
        final reopened = storageIn(dir, name: 'vault.bin');
        expect((await reopened.readBytes()).bytes, replacement);
      }),
    );

    test(
      'an empty blob is a stored document',
      () => run((dir) async {
        final storage = storageIn(dir, name: 'vault.bin');
        final created = await storage.createIfAbsentBytes(const <int>[]);
        expect(
          created.isCommitted,
          isTrue,
          reason: 'a zero-byte vault is a document, not absence',
        );
        expect(File('${dir.path}/vault.bin').existsSync(), isTrue);
        final document = await storage.readBytes();
        expect(document.bytes, isEmpty);
        expect(document.revision, revisionOfBytes(const <int>[]));
      }),
    );

    test(
      'an absent file is NOT_FOUND and never an empty blob',
      () => run((dir) async {
        // STO-05, in its byte form: an unreadable location is not an
        // absent document, and an absent document is not an empty
        // one — a host must never seed over a file it could
        // not read.
        final storage = storageIn(dir, name: 'vault.bin');
        final failure = await captureError(storage.readBytes());
        expect((failure! as AisetFailure).code, AisetErrorCode.notFound);
      }),
    );
  });

  group('P2: opaque native compare-and-swap', () {
    test(
      'a stale revision conflicts and leaves the file whole',
      () => run((dir) async {
        final storage = storageIn(dir, name: 'vault.bin');
        await storage.createIfAbsentBytes(undecodable);
        final result = await storage.compareAndSwapBytes(
          expectedRevision: revisionOfBytes(
            List<int>.filled(undecodable.length, 7),
          ),
          bytes: List<int>.filled(64, 9),
        );
        expect(result.status, AisetCommitStatus.revisionConflict);
        expect(
          result.revision,
          revisionOfBytes(undecodable),
          reason: 'the conflict reports the revision the file holds',
        );
        expect(
          File('${dir.path}/vault.bin').readAsBytesSync(),
          undecodable,
          reason: 'a refused write touched no byte',
        );
      }),
    );

    test(
      'a blank expected revision is rejected before the lock',
      () => run((dir) async {
        // The same precondition the text CAS applies: a caller
        // that bypassed the pipeline gets a refusal, never an
        // unconditional overwrite.
        final storage = storageIn(dir, name: 'vault.bin');
        await storage.createIfAbsentBytes(undecodable);
        final result = await storage.compareAndSwapBytes(
          expectedRevision: '  ',
          bytes: const [1, 2],
        );
        expect(result.status, AisetCommitStatus.rejected);
        expect(File('${dir.path}/vault.bin').readAsBytesSync(), undecodable);
      }),
    );

    test(
      'a create against an existing file converges on the winner',
      () => run((dir) async {
        final storage = storageIn(dir, name: 'vault.bin');
        await storage.createIfAbsentBytes(undecodable);
        final result = await storage.createIfAbsentBytes(const [1, 2, 3]);
        expect(result.status, AisetCommitStatus.alreadyExists);
        expect(result.revision, revisionOfBytes(undecodable));
        expect(File('${dir.path}/vault.bin').readAsBytesSync(), undecodable);
      }),
    );

    test(
      'a CAS against an absent file refuses rather than creating',
      () => run((dir) async {
        // Amendment 11 create-if-absent is the only
        // absent-to-present transition, and the opaque path
        // inherits that rule from the shared critical
        // section rather than inventing a byte-shaped exception.
        final storage = storageIn(dir, name: 'vault.bin');
        final result = await storage.compareAndSwapBytes(
          expectedRevision: 'sha256:x',
          bytes: const [1],
        );
        expect(result.status, AisetCommitStatus.revisionConflict);
        expect(File('${dir.path}/vault.bin').existsSync(), isFalse);
      }),
    );
  });

  group('P2: the opaque size limit', () {
    test(
      'a create over the limit is refused and writes no file',
      () => run((dir) async {
        final storage = storageIn(
          dir,
          name: 'vault.bin',
          settings: const AisetNativeFileSettings(
            limits: Limits(maxFileSize: 8),
          ),
        );
        final result = await storage.createIfAbsentBytes(undecodable);
        expect(result.status, AisetCommitStatus.rejected);
        expect(result.detail, contains('8-byte limit'));
        expect(
          File('${dir.path}/vault.bin').existsSync(),
          isFalse,
          reason: 'a refused create leaves no partial document',
        );
      }),
    );

    test(
      'a CAS over the limit keeps the previous version intact',
      () => run((dir) async {
        final storage = storageIn(
          dir,
          name: 'vault.bin',
          settings: const AisetNativeFileSettings(
            limits: Limits(maxFileSize: 32),
          ),
        );
        await storage.createIfAbsentBytes(undecodable);
        final before = File('${dir.path}/vault.bin').readAsBytesSync();
        final result = await storage.compareAndSwapBytes(
          expectedRevision: revisionOfBytes(undecodable),
          bytes: List<int>.filled(4096, 5),
        );
        expect(result.status, AisetCommitStatus.rejected);
        expect(
          File('${dir.path}/vault.bin').readAsBytesSync(),
          before,
          reason:
              'the quota is checked before the lock, so the '
              'file and the backup chain are untouched',
        );
      }),
    );

    test(
      'a read of an over-limit file is refused, not truncated',
      () => run((dir) async {
        File('${dir.path}/vault.bin').writeAsBytesSync(List<int>.filled(64, 3));
        final storage = storageIn(
          dir,
          name: 'vault.bin',
          settings: const AisetNativeFileSettings(
            limits: Limits(maxFileSize: 16),
          ),
        );
        final failure = await captureError(storage.readBytes());
        expect((failure! as AisetFailure).code, AisetErrorCode.payloadTooLarge);
      }),
    );

    test(
      'a blob exactly at the limit is accepted',
      () => run((dir) async {
        // The boundary is `> maxFileSize`: an off-by-one quota would
        // refuse a legal document, and only the
        // exact-length case can see the difference.
        final blob = Uint8List.fromList(List<int>.filled(16, 0xff));
        final storage = storageIn(
          dir,
          name: 'vault.bin',
          settings: const AisetNativeFileSettings(
            limits: Limits(maxFileSize: 16),
          ),
        );
        expect(
          (await storage.createIfAbsentBytes(blob)).status,
          AisetCommitStatus.committed,
        );
        expect((await storage.readBytes()).bytes, blob);
      }),
    );
  });

  group('P2: opaque capabilities and the text path', () {
    test('the adapter declares the byte port', () {
      final dir = Directory.systemTemp.createTempSync('p2cap');
      addTearDown(() {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });
      final caps = storageIn(dir).capabilities;
      expect(
        caps.supportsOpaque,
        isTrue,
        reason:
            'the same file, lock and replace path serve bytes, '
            'so the promise is real and not decoration',
      );
      expect(caps.conditionalWrite, isTrue);
      expect(caps.sourcePreservation, isTrue);
      expect(
        caps.validationAuthority,
        ValidationAuthority.none,
        reason:
            'already the honest text answer: `none` is NOT what '
            'distinguishes an opaque store, supportsOpaque is',
      );
    });

    test(
      'the text document round trip is unchanged by the byte port',
      () => run((dir) async {
        // The regression guard for the shared critical
        // sections: an ordinary text document written by the
        // text port still round-trips verbatim, BOM included, and
        // keeps its A42 mark-preserving behavior.
        final source = '\u{feff}// keep\n{ a: 1 }  // tail\n';
        final storage = storageIn(dir);
        final created = await storage.createIfAbsent(source);
        expect(created.isCommitted, isTrue);
        final bytes = File('${dir.path}/cfg.json5').readAsBytesSync();
        expect(
          bytes,
          utf8.encode(source),
          reason: 'the mark is stored, not stripped',
        );
        final stored = await storage.read();
        expect(stored.sourceText, source);
        expect(stored.revision, revisionOfBytes(bytes));
        final result = await storage.compareAndSwap(
          expectedRevision: stored.revision,
          sourceText: '{ a: 2 }',
        );
        expect(result.status, AisetCommitStatus.committed);
        expect(
          File('${dir.path}/cfg.json5').readAsBytesSync(),
          utf8.encode('{ a: 2 }'),
        );
      }),
    );

    test(
      'a byte create and a text create share one file and one rule',
      () => run((dir) async {
        // The single-lock, single-file claim: whichever port
        // creates first wins, and the other converges on the
        // existing bytes rather than overwriting them.
        final storage = storageIn(dir, name: 'vault.bin');
        final bytes = await storage.createIfAbsentBytes(undecodable);
        expect(bytes.status, AisetCommitStatus.committed);
        final text = await storage.createIfAbsent('{ a: 1 }');
        expect(text.status, AisetCommitStatus.alreadyExists);
        expect(text.revision, revisionOfBytes(undecodable));
        expect(File('${dir.path}/vault.bin').readAsBytesSync(), undecodable);
      }),
    );
  });

  group('P2: an opaque document through the service over a real file', () {
    test(
      'readOpaque and writeOpaque drive the file with no parse',
      () => run((dir) async {
        final storage = storageIn(dir, name: 'vault.bin');
        final service = AisetService();
        service.register(
          AisetDocumentRegistration(
            documentId: 'vault',
            storage: storage,
            descriptorSource: kOpaquePlaceholderDescriptor,
            opaque: true,
          ),
        );
        final demo = Principal.demo();

        final created = await storage.createIfAbsentBytes(undecodable);
        expect(created.isCommitted, isTrue);

        final read = await service.readOpaque('vault', principal: demo);
        expect(read.bytes, undecodable);
        expect(read.revision, revisionOfBytes(undecodable));

        final replacement = Uint8List.fromList(<int>[
          0xde,
          0xad,
          0xbe,
          0xef,
          0xff,
        ]);
        final written = await service.writeOpaque(
          'vault',
          bytes: replacement,
          expectedRevision: read.revision,
          principal: demo,
        );
        expect(written.status, AisetCommitStatus.committed);
        expect(
          File('${dir.path}/vault.bin').readAsBytesSync(),
          replacement,
          reason: 'the service added no codec, BOM rule or reformat',
        );

        expect(
          await captureError(service.load('vault', principal: demo)),
          isA<AisetFailure>().having(
            (f) => f.code,
            'code',
            AisetErrorCode.unsupportedCapability,
          ),
          reason: 'the file behind a live vault is never parsed on the side',
        );
      }),
    );

    test(
      'a stale service-level write leaves the file byte-identical',
      () => run((dir) async {
        final storage = storageIn(dir, name: 'vault.bin');
        final service = AisetService();
        service.register(
          AisetDocumentRegistration(
            documentId: 'vault',
            storage: storage,
            descriptorSource: kOpaquePlaceholderDescriptor,
            opaque: true,
          ),
        );
        final demo = Principal.demo();
        await storage.createIfAbsentBytes(undecodable);
        final result = await service.writeOpaque(
          'vault',
          bytes: const [1, 2, 3],
          expectedRevision: revisionOfBytes(const [9]),
          principal: demo,
        );
        expect(result.status, AisetCommitStatus.revisionConflict);
        expect(File('${dir.path}/vault.bin').readAsBytesSync(), undecodable);
      }),
    );
  });
}
