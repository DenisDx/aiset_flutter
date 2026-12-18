/// The opaque document mode (phase **P2**, `spec_aiset_extensions.md`
/// A-P6, design frozen in `proposal_aiset_flutter_update1.md`
/// "P2 design").
///
/// A document registered `opaque: true` holds bytes the engine
/// NEVER parses or validates. This suite pins the three properties that
/// make that promise worth shipping:
///
/// 1. **Byte exactness.** What goes into [AisetOpaqueStorage] comes back
///    unchanged, including bytes no UTF-8 decoder accepts. Nothing on
///    the path is a codec.
/// 2. **The revision protocol.** The blob's identity is
///    [sourceRevisionOfBytes] over exactly those bytes, so one CAS
///    discipline covers text and opaque documents alike.
/// 3. **The refusal of every parse-implying surface.** `load`, `get`,
///    `applyOperations` and the rest answer `UNSUPPORTED_CAPABILITY`.
///    The engine does not half-validate an encrypted vault: presenting
///    a partial check as validation is what
///    `spec_aiset_extensions.md` A-P6 and the project
///    instruction code forbid.
///
/// The size limit is the one policy the engine does enforce, and
/// [Limits.maxFileSize] has NO reader in the core value walk: the store
/// applies it itself, so the refusal-and-stores-nothing cases here are
/// the whole of that guarantee for a memory document.
///
/// Hermetic: no fixture file, no Python clone, no `AISET_PYTHON_BASELINE`.
library;

import 'dart:async';

import 'package:aiset_core/aiset_core.dart';
import 'package:test/test.dart';

/// A body no text port could carry: an over-long sequence, a lone
/// continuation byte and a surrogate pair — the shape of an
/// encrypted vault blob. This is what makes "byte-exact" a real claim
/// rather than a round trip of ASCII.
final List<int> vaultBytes = List<int>.unmodifiable(<int>[
  0x00,
  0x01,
  0x02,
  0xff,
  0xfe,
  0x80,
  0xc3,
  0x28,
  0xed,
  0xa0,
  0x80,
  0xf0,
  0x9f,
]);

/// A second non-decodable blob of the same length, so a refused
/// write can never be confused with the stored original.
final List<int> otherVaultBytes = List<int>.unmodifiable(<int>[
  0xfe,
  0xfd,
  0xfc,
  0x00,
  0x01,
  0x02,
  0x03,
  0x04,
  0x05,
  0x06,
  0x07,
  0x08,
  0x09,
]);

/// The descriptor revision [kOpaquePlaceholderDescriptor] compiles to.
///
/// Characterization pin, not a magic constant: the placeholder is a
/// published const whose text hosts embed in their registrations, and
/// its revision is echoed as `descriptorRevision` by every opaque
/// write result. Re-spelling the const changes that
/// revision, i.e. a wire-visible change, so it is asserted here.
const String placeholderDescriptorRevision =
    'sha256:7082d17ace1aa2cbd0d70b9fae49746b';

/// The fully permitted host principal.
final Principal host = Principal.demo();

/// A service with one opaque document backed by [storage].
AisetService serviceWith(AisetOpaqueStorage storage, {String id = 'vault'}) {
  final service = AisetService();
  service.register(
    AisetDocumentRegistration(
      documentId: id,
      storage: storage as AisetStorage,
      descriptorSource: kOpaquePlaceholderDescriptor,
      opaque: true,
    ),
  );
  return service;
}

/// A service holding one ordinary TEXT document, for the cases that have
/// to prove P2 changed nothing on the text path.
AisetService textService() {
  final service = AisetService();
  service.register(
    AisetDocumentRegistration(
      documentId: 'cfg',
      storage: AisetMemoryStorage(initialText: '{ a: 1 }'),
      descriptorSource:
          '{ descriptor_version: "1.0", project: "p", config_version: "1",'
          ' root: { type: "object", children: { a: { type: "int" } } } }',
    ),
  );
  return service;
}

/// The revision pair a text write would need.
const RevisionPair anyPair = RevisionPair(
  source: 'sha256:none',
  descriptor: 'sha256:none',
);

/// One set operation, for the write surfaces that take a batch.
const AisetOperation setOp = AisetOperation(
  kind: AisetOperationKind.set,
  path: '/a',
  valueText: '1',
);

/// Whether two byte lists hold the same bytes.
///
/// A `Uint8List` compares by identity, so `==` between a stored blob and
/// a fresh list is false even for equal bytes: every byte-exactness
/// expectation goes through this function, which is what keeps the pin
/// able to fail.
bool sameBytes(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// The stable code of the [AisetFailure] [body] throws, or `null` when
/// it completes.
///
/// [body] may be synchronous: `descriptorSourceOf` and `subscribe`
/// throw before any future exists, and a gate that only held for
/// the async surfaces would be half the gate.
Future<String?> failureCode(Object? Function() body) async {
  try {
    final value = body();
    if (value is Future) await value;
    return null;
  } on AisetFailure catch (failure) {
    return failure.code;
  }
}

/// Asserts that running [body] throws an [AisetFailure] with [code].
Future<void> expectCode(
  Object? Function() body,
  String code, {
  String reason = '',
}) async {
  expect(await failureCode(body), code, reason: reason);
}

void main() {
  group('P2: opaque memory round-trip', () {
    test('an undecodable blob comes back byte for byte', () async {
      final storage = AisetMemoryOpaqueStorage(initialBytes: vaultBytes);
      final document = await storage.readBytes();
      expect(
        sameBytes(document.bytes, vaultBytes),
        isTrue,
        reason: 'no codec may touch an opaque body',
      );
      expect(
        document.loadedFrom,
        'memory',
        reason: 'the per-load provenance token of this store',
      );
    });

    test('the revision is sha256 over exactly those bytes', () async {
      final storage = AisetMemoryOpaqueStorage(initialBytes: vaultBytes);
      final document = await storage.readBytes();
      expect(
        document.revision,
        sourceRevisionOfBytes(vaultBytes),
        reason: 'one revision discipline for text and opaque documents',
      );
      expect(document.revision, storage.revision);
    });

    test('an empty document is a blob, not absence', () async {
      // List<int>.empty() rather than the const default, so
      // the case states the seed it means: a zero-byte vault that
      // IS stored.
      final storage = AisetMemoryOpaqueStorage(initialBytes: List<int>.empty());
      expect(
        storage.isAbsent,
        isFalse,
        reason: 'a zero-byte vault IS stored; absence is the `absent:` seed',
      );
      final document = await storage.readBytes();
      expect(document.bytes, isEmpty);
      expect(document.revision, sourceRevisionOfBytes(const <int>[]));
    });

    test('no text view exists on a byte store', () async {
      // The three AisetStorage members are present only because
      // AisetDocumentRegistration.storage takes that type. Answering a
      // text read of a vault blob by decoding it would be the parse
      // A-P6 forbids, so the refusal is loud and names the byte port.
      final storage = AisetMemoryOpaqueStorage(initialBytes: vaultBytes);
      await expectCode(
        () => storage.read(),
        AisetErrorCode.unsupportedCapability,
      );
      await expectCode(
        () => storage.compareAndSwap(
          expectedRevision: 'sha256:x',
          sourceText: '{ a: 1 }',
        ),
        AisetErrorCode.unsupportedCapability,
      );
      await expectCode(
        () => storage.createIfAbsent('{ a: 1 }'),
        AisetErrorCode.unsupportedCapability,
      );
      expect(storage.capabilities.supportsOpaque, isTrue);
    });

    test('the store and the caller cannot mutate one another', () async {
      // The copies are the contract: a host that reuses its encryption
      // buffer must not rewrite a stored vault, and a caller that
      // edits what [readBytes] handed back must not reach the store.
      final seed = List<int>.of(vaultBytes);
      final storage = AisetMemoryOpaqueStorage(initialBytes: seed);
      seed[0] = 0x7f;
      expect(
        sameBytes(storage.bytes!, vaultBytes),
        isTrue,
        reason: 'the seed list is copied at construction',
      );

      final handed = await storage.readBytes();
      handed.bytes[1] = 0x7f;
      expect(
        sameBytes((await storage.readBytes()).bytes, vaultBytes),
        isTrue,
        reason: 'the returned list is a copy',
      );
    });

    test('the placeholder descriptor compiles and declares no schema', () {
      expect(
        descriptorRevision(kOpaquePlaceholderDescriptor),
        placeholderDescriptorRevision,
      );
      final descriptor = compileDescriptor(kOpaquePlaceholderDescriptor);
      expect(descriptor.root.type, 'object');
      expect(
        descriptor.root.children ?? const <String, DescriptorNode>{},
        isEmpty,
        reason: 'the placeholder validates nothing, so it declares no children',
      );
    });
  });

  group('P2: opaque memory compare-and-swap', () {
    test('the current revision commits a whole-blob replacement', () async {
      final storage = AisetMemoryOpaqueStorage(initialBytes: vaultBytes);
      final result = await storage.compareAndSwapBytes(
        expectedRevision: sourceRevisionOfBytes(vaultBytes),
        bytes: otherVaultBytes,
      );
      expect(result.status, AisetCommitStatus.committed);
      expect(result.revision, sourceRevisionOfBytes(otherVaultBytes));
      expect(
        sameBytes((await storage.readBytes()).bytes, otherVaultBytes),
        isTrue,
      );
    });

    test('a stale revision conflicts and stores nothing', () async {
      final storage = AisetMemoryOpaqueStorage(initialBytes: vaultBytes);
      final result = await storage.compareAndSwapBytes(
        expectedRevision: sourceRevisionOfBytes(otherVaultBytes),
        bytes: otherVaultBytes,
      );
      expect(result.status, AisetCommitStatus.revisionConflict);
      expect(
        result.revision,
        sourceRevisionOfBytes(vaultBytes),
        reason:
            'the conflict reports what the store holds, which is what a '
            'client needs to recover',
      );
      expect(
        sameBytes((await storage.readBytes()).bytes, vaultBytes),
        isTrue,
        reason: 'a refused write touches no byte',
      );
    });

    test('a create converges on the existing blob', () async {
      final storage = AisetMemoryOpaqueStorage(initialBytes: vaultBytes);
      final result = await storage.createIfAbsentBytes(otherVaultBytes);
      expect(result.status, AisetCommitStatus.alreadyExists);
      expect(result.revision, sourceRevisionOfBytes(vaultBytes));
      expect(sameBytes((await storage.readBytes()).bytes, vaultBytes), isTrue);
    });

    test('a create confirms into an absent store', () async {
      final storage = AisetMemoryOpaqueStorage(absent: true);
      expect(storage.isAbsent, isTrue);
      await expectCode(() => storage.readBytes(), AisetErrorCode.notFound);
      final result = await storage.createIfAbsentBytes(vaultBytes);
      expect(result.status, AisetCommitStatus.committed);
      expect(sameBytes((await storage.readBytes()).bytes, vaultBytes), isTrue);
    });
  });

  group('P2: the opaque size limit is enforced by the store', () {
    test('a create over the limit is refused and stores nothing', () async {
      final storage = AisetMemoryOpaqueStorage(
        absent: true,
        limits: const Limits(maxFileSize: 4),
      );
      final result = await storage.createIfAbsentBytes(vaultBytes);
      expect(result.status, AisetCommitStatus.rejected);
      expect(result.detail, contains('4-byte limit'));
      expect(
        storage.isAbsent,
        isTrue,
        reason: 'a refused create must not leave a partial document',
      );
    });

    test('a compare-and-swap over the limit keeps the old blob', () async {
      final storage = AisetMemoryOpaqueStorage(
        initialBytes: vaultBytes,
        limits: const Limits(maxFileSize: 4),
      );
      final result = await storage.compareAndSwapBytes(
        expectedRevision: storage.revision!,
        bytes: otherVaultBytes,
      );
      expect(result.status, AisetCommitStatus.rejected);
      expect(
        sameBytes((await storage.readBytes()).bytes, vaultBytes),
        isTrue,
        reason: 'the oversized candidate never reached the store',
      );
    });

    test('a blob exactly at the limit is accepted', () async {
      // The boundary is `> maxFileSize`, not `>=`: an adapter that
      // off-by-one'd its quota would refuse a legal document.
      final storage = AisetMemoryOpaqueStorage(
        absent: true,
        limits: Limits(maxFileSize: vaultBytes.length),
      );
      final result = await storage.createIfAbsentBytes(vaultBytes);
      expect(result.status, AisetCommitStatus.committed);
    });

    test(
      'a writeOpaque over the service limit is refused and stores nothing',
      () async {
        // The service does not re-check the quota — the store owns
        // it — so this pins the wiring: the registration's adapter is
        // the one that answers, and the refusal leaves the
        // vault exactly as it was.
        final storage = AisetMemoryOpaqueStorage(
          initialBytes: vaultBytes,
          limits: const Limits(maxFileSize: 8),
        );
        final service = serviceWith(storage);
        final result = await service.writeOpaque(
          'vault',
          bytes: otherVaultBytes,
          expectedRevision: sourceRevisionOfBytes(vaultBytes),
          principal: host,
        );
        expect(result.status, AisetCommitStatus.rejected);
        expect(
          sameBytes(
            (await service.readOpaque('vault', principal: host)).bytes,
            vaultBytes,
          ),
          isTrue,
        );
      },
    );
  });

  group('P2: the service routes opaque documents through the byte port', () {
    test('readOpaque hands back the stored bytes', () async {
      final service = serviceWith(
        AisetMemoryOpaqueStorage(initialBytes: vaultBytes),
      );
      final document = await service.readOpaque('vault', principal: host);
      expect(sameBytes(document.bytes, vaultBytes), isTrue);
      expect(document.revision, sourceRevisionOfBytes(vaultBytes));
    });

    test(
      'writeOpaque replaces the whole blob under the revision protocol',
      () async {
        final service = serviceWith(
          AisetMemoryOpaqueStorage(initialBytes: vaultBytes),
        );
        final current = await service.readOpaque('vault', principal: host);
        final result = await service.writeOpaque(
          'vault',
          bytes: otherVaultBytes,
          expectedRevision: current.revision,
          principal: host,
        );
        expect(result.status, AisetCommitStatus.committed);
        expect(
          sameBytes(
            (await service.readOpaque('vault', principal: host)).bytes,
            otherVaultBytes,
          ),
          isTrue,
        );
      },
    );

    test(
      'writeOpaque with a stale revision conflicts through the service',
      () async {
        final storage = AisetMemoryOpaqueStorage(initialBytes: vaultBytes);
        final service = serviceWith(storage);
        final result = await service.writeOpaque(
          'vault',
          bytes: otherVaultBytes,
          expectedRevision: sourceRevisionOfBytes(otherVaultBytes),
          principal: host,
        );
        expect(result.status, AisetCommitStatus.revisionConflict);
        expect(sameBytes(storage.bytes!, vaultBytes), isTrue);
      },
    );

    test(
      'readOpaque is gated on the SOURCE permission, not the effective one',
      () async {
        // The opaque body IS the raw stored source. `readEffective` is the
        // gate of load, which hands over a parsed and projected tree: no
        // such view exists here, so a principal that holds only
        // readEffective is refused and one that holds readSource is served.
        final service = serviceWith(
          AisetMemoryOpaqueStorage(initialBytes: vaultBytes),
        );
        await expectCode(
          () => service.readOpaque(
            'vault',
            principal: Principal('viewer', {AisetPermission.readEffective}),
          ),
          AisetErrorCode.forbidden,
          reason: 'readEffective must not buy the raw bytes',
        );
        final served = await service.readOpaque(
          'vault',
          principal: Principal('source', {AisetPermission.readSource}),
        );
        expect(sameBytes(served.bytes, vaultBytes), isTrue);
      },
    );

    test('writeOpaque is gated on the write permission', () async {
      // A durable whole-blob replacement is the same act
      // applyOperations gates on `write` outside a dry run. Reading
      // the source or running a validation does not license overwriting
      // the vault.
      final storage = AisetMemoryOpaqueStorage(initialBytes: vaultBytes);
      final service = serviceWith(storage);
      final current = sourceRevisionOfBytes(vaultBytes);
      for (final permission in const [
        AisetPermission.readSource,
        AisetPermission.validate,
        AisetPermission.readSecret,
      ]) {
        await expectCode(
          () => service.writeOpaque(
            'vault',
            bytes: const <int>[0xff],
            expectedRevision: current,
            principal: Principal('p', {permission}),
          ),
          AisetErrorCode.forbidden,
          reason: '$permission alone must not author a whole-blob write',
        );
        expect(
          sameBytes(storage.bytes!, vaultBytes),
          isTrue,
          reason: 'a refused write stores nothing',
        );
      }
      final writer = Principal('w', {AisetPermission.write});
      final result = await service.writeOpaque(
        'vault',
        bytes: otherVaultBytes,
        expectedRevision: current,
        principal: writer,
      );
      expect(
        result.status,
        AisetCommitStatus.committed,
        reason: 'write is the permission the gate needs',
      );
    });

    test('an anonymous principal is refused both surfaces', () async {
      final service = serviceWith(
        AisetMemoryOpaqueStorage(initialBytes: vaultBytes),
      );
      final nobody = Principal.none('nobody');
      await expectCode(
        () => service.readOpaque('vault', principal: nobody),
        AisetErrorCode.forbidden,
      );
      await expectCode(
        () => service.writeOpaque(
          'vault',
          bytes: const <int>[1],
          expectedRevision: 'x',
          principal: nobody,
        ),
        AisetErrorCode.forbidden,
      );
    });

    test('an unregistered document id is NOT_FOUND on both surfaces', () async {
      final service = serviceWith(
        AisetMemoryOpaqueStorage(initialBytes: vaultBytes),
      );
      await expectCode(
        () => service.readOpaque('absent-doc', principal: host),
        AisetErrorCode.notFound,
      );
      await expectCode(
        () => service.writeOpaque(
          'absent-doc',
          bytes: const <int>[1],
          expectedRevision: 'x',
          principal: host,
        ),
        AisetErrorCode.notFound,
      );
    });

    test('the byte surfaces refuse a TEXT document instead of bypassing the pipeline', () async {
      // The mirror of the parse refusals: readOpaque/writeOpaque are the
      // opaque surfaces, and using one on a text document would replace
      // a preserved source behind the pipeline that owns it.
      final service = textService();
      await expectCode(
        () => service.readOpaque('cfg', principal: host),
        AisetErrorCode.badRequest,
      );
      await expectCode(
        () => service.writeOpaque(
          'cfg',
          bytes: const <int>[1],
          expectedRevision: 'x',
          principal: host,
        ),
        AisetErrorCode.badRequest,
      );
      expect(
        (await service.load('cfg', principal: host)).sourceRevision,
        sourceRevisionOfText('{ a: 1 }'),
        reason: 'the text path is untouched by the new surfaces',
      );
    });

    test(
      'an opaque registration on a text-only adapter is UNSUPPORTED_CAPABILITY',
      () async {
        // The failure mode this pin exists for is a SILENT FALLBACK to the
        // text port: the bytes of a vault are not valid UTF-8 in general,
        // so a fallback would either crash in a codec or hand out a
        // decoded guess. Refusal is the only honest answer.
        final service = AisetService();
        service.register(
          AisetDocumentRegistration(
            documentId: 'misconfigured',
            storage: AisetMemoryStorage(initialText: '{ a: 1 }'),
            descriptorSource: kOpaquePlaceholderDescriptor,
            opaque: true,
          ),
        );
        await expectCode(
          () => service.readOpaque('misconfigured', principal: host),
          AisetErrorCode.unsupportedCapability,
        );
        await expectCode(
          () => service.writeOpaque(
            'misconfigured',
            bytes: const <int>[1],
            expectedRevision: 'x',
            principal: host,
          ),
          AisetErrorCode.unsupportedCapability,
        );
      },
    );

    test(
      'an undeclared byte port is refused even when the adapter implements it',
      () async {
        // An adapter that implements AisetOpaqueStorage but
        // declares supportsOpaque: false is lying about one of the two,
        // and the capability is the truth the pipeline is allowed to
        // use (SPEC.md amendment 11): it is refused, never used.
        final service = serviceWith(_UndeclaredOpaqueStorage());
        await expectCode(
          () => service.readOpaque('vault', principal: host),
          AisetErrorCode.unsupportedCapability,
        );
        await expectCode(
          () => service.writeOpaque(
            'vault',
            bytes: const <int>[1],
            expectedRevision: 'x',
            principal: host,
          ),
          AisetErrorCode.unsupportedCapability,
        );
      },
    );

    test(
      'an opaque write is audited by size and outcome, never by content',
      () async {
        // SEC-02 / amendment 36: the audit trail may not carry
        // configured values, and for an opaque document the value
        // IS the whole encrypted blob.
        final records = <Map<String, Object?>>[];
        final service =
            AisetService(
              audit: (name, payload) =>
                  records.add(<String, Object?>{'name': name, ...payload}),
            )..register(
              AisetDocumentRegistration(
                documentId: 'vault',
                storage: AisetMemoryOpaqueStorage(initialBytes: vaultBytes),
                descriptorSource: kOpaquePlaceholderDescriptor,
                opaque: true,
              ),
            );
        final current = await service.readOpaque('vault', principal: host);
        await service.writeOpaque(
          'vault',
          bytes: otherVaultBytes,
          expectedRevision: current.revision,
          principal: host,
        );
        final written = records
            .where((r) => r['name'] == 'opaque_write')
            .toList();
        expect(
          written,
          hasLength(1),
          reason: 'the whole-blob write is auditable',
        );
        expect(written.single['status'], AisetCommitStatus.committed.label);
        expect(written.single['bytes'], otherVaultBytes.length);
        for (final value in written.single.values) {
          expect(
            value,
            isNot(isA<List<int>>()),
            reason: 'the payload never carries the blob',
          );
        }
        expect(
          records.map((r) => r['name']),
          isNot(contains('operations')),
          reason: 'the text pipeline emitted no event for a byte write',
        );
      },
    );
  });

  group('P2: every parse-implying surface refuses an opaque document', () {
    late AisetService service;
    late _CountingOpaqueStorage storage;
    late String stored;

    setUp(() {
      storage = _CountingOpaqueStorage(vaultBytes);
      service = serviceWith(storage);
      stored = sourceRevisionOfBytes(vaultBytes);
    });

    /// The two assertions of this group, per surface: [body] is refused
    /// with `UNSUPPORTED_CAPABILITY` — the code that says "this build
    /// will not do the thing you asked" instead of pretending a check
    /// ran — and the refusal happened BEFORE the store, i.e. the surface
    /// did not read the vault in order to discover that it cannot
    /// parse it. The second half is what makes each
    /// case an individual pin of the gate rather than a
    /// repeat of one shared assertion.
    Future<void> refuses(String label, Future<Object?> Function() body) async {
      final before = storage.portCalls;
      await expectCode(
        body,
        AisetErrorCode.unsupportedCapability,
        reason: '$label implies parsing the opaque body',
      );
      expect(
        storage.portCalls,
        before,
        reason: '$label was refused without entering either port of the store',
      );
    }

    test(
      'load',
      () async => refuses('load', () => service.load('vault', principal: host)),
    );
    test(
      'reread',
      () async =>
          refuses('reread', () => service.reread('vault', principal: host)),
    );
    test(
      'get',
      () async =>
          refuses('get', () => service.get('vault', '', principal: host)),
    );
    test(
      'getTree',
      () async =>
          refuses('getTree', () => service.getTree('vault', principal: host)),
    );
    test(
      'applyOperations',
      () async => refuses(
        'applyOperations',
        () => service.applyOperations(
          'vault',
          const [setOp],
          expected: anyPair,
          principal: host,
        ),
      ),
    );
    test(
      'applyOperations dry run',
      () async => refuses(
        'applyOperations dry run',
        () => service.applyOperations(
          'vault',
          const [setOp],
          expected: anyPair,
          principal: host,
          dryRun: true,
        ),
      ),
    );
    test(
      'validateOperations',
      () async => refuses(
        'validateOperations',
        () => service.validateOperations(
          'vault',
          const [setOp],
          expected: anyPair,
          principal: host,
        ),
      ),
    );
    test(
      'setValue',
      () async => refuses(
        'setValue',
        () => service.setValue(
          'vault',
          '/a',
          '1',
          expected: anyPair,
          principal: host,
        ),
      ),
    );
    test(
      'validateValue',
      () async => refuses(
        'validateValue',
        () => service.validateValue(
          'vault',
          '/a',
          '1',
          expected: anyPair,
          principal: host,
        ),
      ),
    );
    test(
      'validateDocumentSource',
      () async => refuses(
        'validateDocumentSource',
        () => service.validateDocumentSource(
          'vault',
          '{ a: 1 }',
          principal: host,
        ),
      ),
    );
    test(
      'importDocument',
      () async => refuses(
        'importDocument',
        () => service.importDocument('vault', '{ a: 1 }', principal: host),
      ),
    );
    test(
      'exportDocument',
      () async => refuses(
        'exportDocument',
        () => service.exportDocument('vault', principal: host),
      ),
    );
    test(
      'doctor',
      () async =>
          refuses('doctor', () => service.doctor('vault', principal: host)),
    );
    test(
      'confirmApplied',
      () async => refuses(
        'confirmApplied',
        () => service.confirmApplied('vault', stored, principal: host),
      ),
    );
    test(
      'revisionPair',
      () async => refuses(
        'revisionPair',
        () => service.revisionPair('vault', principal: host),
      ),
    );
    test(
      'descriptorSourceOf',
      () async => refuses(
        'descriptorSourceOf',
        () async => service.descriptorSourceOf('vault', principal: host),
      ),
    );
    test(
      'subscribe',
      () async => refuses(
        'subscribe',
        () async =>
            service.subscribe('vault', const ['/a'], (_) {}, principal: host),
      ),
    );

    test('a refused surface read nothing and wrote nothing', () async {
      // The refusal must PRECEDE the store: an engine that reads the
      // vault to discover it cannot parse it has already done
      // the thing A-P6 forbids.
      final storage = _CountingOpaqueStorage(vaultBytes);
      final counting = serviceWith(storage);
      await expectCode(
        () => counting.load('vault', principal: host),
        AisetErrorCode.unsupportedCapability,
      );
      await expectCode(
        () => counting.exportDocument('vault', principal: host),
        AisetErrorCode.unsupportedCapability,
      );
      await expectCode(
        () => counting.descriptorSourceOf('vault', principal: host),
        AisetErrorCode.unsupportedCapability,
      );
      await expectCode(
        () async =>
            counting.subscribe('vault', const ['/a'], (_) {}, principal: host),
        AisetErrorCode.unsupportedCapability,
      );
      expect(storage.textReads, 0, reason: 'the text port was never entered');
      expect(storage.bytesReads, 0, reason: 'not even the byte port was read');
      expect(storage.writes, 0);
    });

    test('the refusal is per document, not per service', () async {
      // One service holding an ordinary document and a vault: the opaque
      // gate must not disable the text path.
      final service = textService()
        ..register(
          AisetDocumentRegistration(
            documentId: 'vault',
            storage: AisetMemoryOpaqueStorage(initialBytes: vaultBytes),
            descriptorSource: kOpaquePlaceholderDescriptor,
            opaque: true,
          ),
        );
      await expectCode(
        () => service.load('vault', principal: host),
        AisetErrorCode.unsupportedCapability,
      );
      expect(
        (await service.load('cfg', principal: host)).sourceRevision,
        sourceRevisionOfText('{ a: 1 }'),
      );
      expect(service.listDocuments(principal: host), ['cfg', 'vault']);
    });

    test('descriptorOf still reports the placeholder revision', () async {
      // NOT a gate: the compiled placeholder is registration metadata,
      // its revision is echoed by every opaque write result, and a host
      // inspecting what it registered has to see it. What is pinned is
      // that it is the placeholder and nothing derived from
      // the body.
      final service = serviceWith(
        AisetMemoryOpaqueStorage(initialBytes: vaultBytes),
      );
      expect(
        service.descriptorOf('vault').revision,
        placeholderDescriptorRevision,
      );
    });

    test(
      'loadLkg refuses an opaque memory document at its own gate',
      () async {
        // loadLkg is the one read path that does not go through
        // _reload, so it gates explicitly. The earlier
        // note here said the surface was "inert" for an
        // opaque document because it bails at the declared
        // loadLkg capability: that was true ONLY of the memory
        // store, which answers that flag false, and it was
        // never a gate. An io adapter configured with a
        // backup chain reports `loadLkg: true`, so a host wiring an
        // opaque io + last-known-good vault would have had its
        // bytes PARSED by `buildSnapshot` — the invariant
        // A-P6 exists to hold. The case is therefore pinned
        // against the refusal, not against a capability answer.
        final service = serviceWith(
          AisetMemoryOpaqueStorage(initialBytes: vaultBytes),
        );
        await expectCode(
          () => service.loadLkg('vault', principal: host),
          AisetErrorCode.unsupportedCapability,
          reason: 'the answer is the opaque refusal, never '
              '`.unavailable` from the capability check that used to '
              'stand in for a gate',
        );
      },
    );

    test('loadLkg refuses an opaque document whose store DOES '
        'promise a last known good', () async {
      // The case the capability answer could not cover, and the one
      // that makes the gate real rather than incidental: the
      // adapter DECLARES `loadLkg: true` and the host wires the
      // seam, so the old code reached the seam and handed the
      // recovered bytes to `buildSnapshot` — the full parse and
      // descriptor-validation path. Here the seam is
      // a VALID copy, so an ungated pipeline answers a
      // successfully validated `AisetSnapshot` for an
      // opaque vault. The gate must refuse BEFORE the
      // capability check, the seam and any parse, and the
      // refusal must not classify as any of the five
      // outcomes.
      final storage = _LkgCapableOpaqueStorage(vaultBytes);
      var seamCalls = 0;
      final service = AisetService()
        ..register(
          AisetDocumentRegistration(
            documentId: 'vault',
            storage: storage as AisetStorage,
            descriptorSource: kOpaquePlaceholderDescriptor,
            opaque: true,
            lastKnownGood: () async {
              seamCalls++;
              // The shape `AisetService.loadLkg` builds a snapshot
              // from: source text plus the revision token.
              // `{}` is what the placeholder
              // descriptor of an opaque registration would accept,
              // i.e. the ungated path really does end in `recovered`
              // rather than in a validation failure.
              return const AisetStoredDocument(
                sourceText: '{}',
                revision: 'sha256:lkg-token',
                loadedFrom: 'lkg',
              );
            },
          ),
        );

      expect(
        storage.capabilities.loadLkg,
        isTrue,
        reason: 'precondition: this adapter promises a fallback chain, so '
            'the capability check alone cannot protect an opaque document',
      );
      await expectCode(
        () => service.loadLkg('vault', principal: host),
        AisetErrorCode.unsupportedCapability,
        reason: 'a declared capability is not permission to '
            'parse an opaque body',
      );
      expect(seamCalls, 0,
          reason: 'the refusal precedes the seam: nothing was read '
              'and nothing was parsed');
    });
  });

  group('P2: the text path is unchanged', () {
    test('a text registration reports no opaque support', () {
      // The regression guard for the default of the new capability flag.
      // It is the FLAG that tells an opaque store apart, NOT
      // validationAuthority: the memory and native-file adapters already
      // declared `none` for their text documents long before P2, so
      // asserting a change there would assert something that never was.
      final capabilities = AisetMemoryStorage(initialText: '{ a: 1 }')
          .capabilities;
      expect(capabilities.supportsOpaque, isFalse);
      expect(
        capabilities.validationAuthority,
        ValidationAuthority.none,
        reason:
            'unchanged: `none` was already the memory store\'s honest '
            'answer and is not the opaque discriminator',
      );
    });

    test('a capabilities literal that omits the flag stays false', () {
      const capabilities = AisetStorageCapabilities(
        mode: StorageMode.local,
        persistent: true,
        conditionalWrite: true,
        crossContextConcurrency: true,
        sourcePreservation: true,
        backup: true,
        history: false,
        loadLkg: true,
        changeNotifications: false,
      );
      expect(
        capabilities.supportsOpaque,
        isFalse,
        reason:
            'the adapters of the other packages declare no opaque support '
            'and must not gain it by editing storage.dart',
      );
    });

    test('the memory opaque store keeps every other memory promise', () {
      final capabilities = AisetMemoryOpaqueStorage(absent: true).capabilities;
      expect(capabilities.supportsOpaque, isTrue);
      expect(capabilities.mode, StorageMode.memory);
      expect(capabilities.persistent, isFalse);
      expect(capabilities.conditionalWrite, isTrue);
      expect(capabilities.crossContextConcurrency, isFalse);
      expect(capabilities.backup, isFalse);
      expect(capabilities.history, isFalse);
      expect(
        capabilities.loadLkg,
        isFalse,
        reason:
            'no last-known-good promise, so service.loadLkg cannot become '
            'a second, ungated read path for an opaque document',
      );
      expect(capabilities.changeNotifications, isFalse);
      expect(
        capabilities.validationAuthority,
        ValidationAuthority.none,
        reason: 'A-P6: an opaque store validates nothing',
      );
    });

    test('an ordinary document still loads, edits and commits', () async {
      final service = textService();
      final snapshot = await service.load('cfg', principal: host);
      final result = await service.setValue(
        'cfg',
        '/a',
        '2',
        expected: RevisionPair(
          source: snapshot.sourceRevision,
          descriptor: snapshot.descriptorRevision,
        ),
        principal: host,
      );
      expect(result.stored, isTrue);
      expect(
        (await service.load('cfg', principal: host)).sourceRevision,
        result.revision,
      );
      expect(
        service.descriptorSourceOf('cfg', principal: host),
        contains('children'),
      );
    });

    test('a text document still refuses an unauthorized reader', () async {
      // The gate P2 added must not have loosened the gates
      // that were already there.
      final service = textService();
      await expectCode(
        () => service.load('cfg', principal: Principal.none('anon')),
        AisetErrorCode.forbidden,
      );
    });
  });

  // The engine's own backstop (batch-test BT-01/BT-02, closed in
  // `bt-fix`). Every case above reaches an opaque document through
  // `AisetService`, whose `_reload` choke point and three explicit gates
  // refuse it. That made the invariant SERVICE-level: the
  // exported engine entry points — `buildCandidate`
  // (`aiset_core.dart`) and `validateResolved` — ran the full
  // parse/resolve/validate over an `opaque: true` registration for
  // any caller who did not go through the service. This is the
  // batch's own recurring class (a second surface that skipped
  // the shared gate), so the flag is now enforced where the
  // parsing actually happens.
  group('P2: the engine refuses an opaque registration at its own door', () {
    /// An opaque registration over [store], for the calls that reach
    /// the engine WITHOUT a service.
    ///
    /// Every body these cases pass is a legal TEXT
    /// document: `b64`-shaped ASCII under the permissive
    /// placeholder would parse, resolve and validate
    /// cleanly. Only the guard can refuse it, which is what
    /// makes each case a pin of the refusal rather than an
    /// accidental pin of a parse failure.
    AisetDocumentRegistration engineRegistration(_CountingOpaqueStorage store) =>
        AisetDocumentRegistration(
          documentId: 'vault',
          storage: store as AisetStorage,
          descriptorSource: kOpaquePlaceholderDescriptor,
          opaque: true,
        );

    test(
      'buildCandidate refuses before parsing anything',
      () async {
        final store = _CountingOpaqueStorage(vaultBytes);
        final failure = await captureFailure(
          () => buildCandidate(
            text: '{ vault: "bG9yZW0gaXBzdW0=" }',
            operations: const [],
            registration: engineRegistration(store),
            principal: host,
            limits: const Limits(),
          ),
        );
        expect(
          failure.code,
          AisetErrorCode.unsupportedCapability,
          reason: 'the engine answers the opaque refusal, never a '
              'placeholder validation: $failure',
        );
        expect(failure.message, contains('opaque'), reason: '$failure');
        expect(
          failure.detail,
          contains('readOpaque'),
          reason: 'the refusal points at the byte path: ${failure.detail}',
        );
        expect(store.portCalls, 0,
            reason: 'the guard sits above every store read');
      },
    );

    test(
      'buildCandidate refuses a body it must never PARSE',
      () async {
        // The decisive half of the case above, and the only
        // observable of "no parsing happened": a source the JSON5
        // parser REJECTS. `buildCandidate`'s base
        // parse is an unguarded Json5Document(text)
        // line whose failure is a Json5ParseException,
        // not an AisetFailure. Delete the head-guard and this
        // call throws a PARSE exception — i.e. the engine
        // parsed the opaque body — and the expectation below
        // goes RED on the exact type. This is what makes
        // the case a pin of no-parse rather
        // than a pin of the refusal text.
        final store = _CountingOpaqueStorage(vaultBytes);
        Object? thrown;
        try {
          buildCandidate(
            text: '{ this is not json5',
            operations: const [],
            registration: engineRegistration(store),
            principal: host,
            limits: const Limits(),
          );
        } on Object catch (error) {
          thrown = error;
        }
        expect(
          thrown,
          isA<AisetFailure>().having(
            (failure) => failure.code,
            'code',
            AisetErrorCode.unsupportedCapability,
          ),
          reason: 'an opaque registration must never reach '
              'Json5Document; anything but the typed refusal here is '
              'the engine parsing the vault: $thrown',
        );
        expect(store.portCalls, 0);
      },
    );

    test(
      'buildCandidate refuses a batch too, with the same answer',
      () async {
        // The seam route (`editSource` → `buildCandidate`)
        // and the service's `applyOperations` route both arrive
        // here; the refusal is the identical
        // `AisetFailure`, so no caller class gets a softer answer.
        final store = _CountingOpaqueStorage(vaultBytes);
        final failure = await captureFailure(
          () => buildCandidate(
            text: '{}',
            operations: const [setOp],
            registration: engineRegistration(store),
            principal: host,
            limits: const Limits(),
          ),
        );
        expect(failure.code, AisetErrorCode.unsupportedCapability);
        expect(failure.detail, contains('kOpaquePlaceholderDescriptor'));
        expect(store.portCalls, 0);
      },
    );

    test(
      'validateResolved refuses an opaque registration directly',
      () async {
        // The third funnel: `validateResolved` is EXPORTED and is
        // `_resolveAndValidate`'s CALLEE, so a guard on the
        // caller alone would leave this door open. Its old
        // behavior is the exact defect: the placeholder
        // descriptor accepts anything, so a
        // `validateResolved` call reported a clean
        // empty issue list for an opaque body — a partial
        // check presented as validation.
        final store = _CountingOpaqueStorage(vaultBytes);
        final registration = engineRegistration(store);
        var threw = false;
        List<AisetIssue>? issues;
        try {
          issues = validateResolved(
            const {'vault': 'bG9yZW0gaXBzdW0='},
            registration,
            const Limits(),
          );
        } on AisetFailure catch (failure) {
          threw = true;
          expect(failure.code, AisetErrorCode.unsupportedCapability);
          expect(failure.message, contains('opaque'));
        }
        expect(
          threw,
          isTrue,
          reason: 'the exported constraint walk must not run the placeholder '
              'walk over an opaque body: ${issues?.length} issues '
              'were reported instead of a refusal',
        );
        expect(store.portCalls, 0);
      },
    );

    test(
      'importDocument refuses an opaque registration and stores nothing',
      () async {
        // The whole-document write route. Its answer is a
        // THROWN AisetFailure, not the failure
        // VALUE of an AisetImportResult: the import runs
        // `validateDocumentSource` first, which reaches the
        // `_reload` choke point, and `_reload` throws — the
        // try/catch of `importDocument` wraps only
        // `registrationOf`. Pinning the actual shape matters: a host
        // that caught only the result value would let the refusal
        // escape. The vault bytes are asserted unchanged as
        // well, which is the half the service group's
        // port-call counter cannot state for a byte store.
        final store = AisetMemoryOpaqueStorage(initialBytes: vaultBytes);
        final service = serviceWith(store);
        await expectCode(
          () => service.importDocument(
            'vault',
            '{ vault: "bG9yZW0gaXBzdW0=" }',
            principal: host,
          ),
          AisetErrorCode.unsupportedCapability,
        );
        expect(sameBytes(store.bytes!, vaultBytes), isTrue,
            reason: 'the vault is exactly as it was');
      },
    );

    test(
      'the engine refusal is the service refusal, byte for byte',
      () async {
        // One invariant, one message. The engine backstop and
        // the service choke point must not drift into two
        // different refusals for the same document, because a
        // host's error handling keys on the code and a
        // support conversation keys on the text.
        final store = _CountingOpaqueStorage(vaultBytes);
        final service = serviceWith(store);
        final engineFailure = await captureFailure(
          () => buildCandidate(
            text: '{}',
            operations: const [],
            registration: engineRegistration(store),
            principal: host,
            limits: const Limits(),
          ),
        );
        final serviceFailure = await captureFailure(
          () => service.load('vault', principal: host),
        );
        expect(engineFailure.code, serviceFailure.code);
        expect(engineFailure.message, serviceFailure.message);
        expect(engineFailure.detail, serviceFailure.detail);
        // And the shared text is pinned, not merely equal on both
        // sides: one helper answers both doors, so a
        // comparison alone would survive a
        // rewording of that helper. This is the
        // wire-visible refusal a host's error handling sees,
        // so it is characterized exactly as the placeholder
        // revision above is.
        expect(
          engineFailure.message,
          "Document 'vault' is opaque: its bytes are never parsed or validated",
          reason: engineFailure.message,
        );
        expect(
          engineFailure.detail,
          'an opaque document (spec_aiset_extensions.md A-P6) is read and '
              'replaced whole through readOpaque and writeOpaque; its descriptor '
              'is the placeholder of kOpaquePlaceholderDescriptor and '
              'validates nothing',
          reason: engineFailure.detail,
        );
      },
    );

    test(
      'a TEXT registration still reaches the engine untouched',
      () async {
        // The guard must cost the ordinary document nothing: the same
        // `buildCandidate` call over the same body with
        // `opaque: false` produces its candidate and reports
        // the placeholder-free issues it always did.
        final registration = AisetDocumentRegistration(
          documentId: 'cfg',
          storage: AisetMemoryStorage(initialText: '{ a: 1 }'),
          descriptorSource:
              '{ descriptor_version: "1.0", project: "p", config_version: "1",'
              ' root: { type: "object", children: { a: { type: "int" } } } }',
        );
        final outcome = buildCandidate(
          text: '{ a: 1 }',
          operations: const [
            AisetOperation(
                kind: AisetOperationKind.set, path: '/a', valueText: '2'),
          ],
          registration: registration,
          principal: host,
          limits: const Limits(),
        );
        expect(outcome.hasErrors, isFalse, reason: '${outcome.issues}');
        expect(outcome.candidateText, isNotNull);
        expect(outcome.candidateText, contains('a: 2'), reason: '${outcome.issues}');
      },
    );
  });
}

/// The [AisetFailure] [body] throws.
///
/// Every engine-guard case below needs the failure's fields, not
/// only its code, so the shared [failureCode] helper of this
/// file is not enough here. A body that completes, or throws
/// anything but an [AisetFailure], fails the case that called it —
/// which is exactly the difference this group
/// pins: the guard's answer is a typed refusal,
/// while an unguarded parse answers a raw
/// `Json5SourceException`.
Future<AisetFailure> captureFailure(FutureOr<Object?> Function() body) async {
  try {
    final value = body();
    if (value is Future) await value;
  } on AisetFailure catch (failure) {
    return failure;
  }
  throw StateError('expected an AisetFailure; nothing was thrown');
}

/// The opaque memory store with its port calls counted, for the case
/// that has to prove a refusal happens BEFORE any read.
///
/// A delegating wrapper rather than a subclass:
/// [AisetMemoryOpaqueStorage] is `final`, and unsealing a library
/// class so one test can spy on it would widen the public contract for
/// every host.
final class _CountingOpaqueStorage implements AisetStorage, AisetOpaqueStorage {
  /// Creates a counting store seeded with [bytes].
  _CountingOpaqueStorage(List<int> bytes)
    : _inner = AisetMemoryOpaqueStorage(initialBytes: bytes);

  final AisetMemoryOpaqueStorage _inner;

  /// How many times the text port was entered.
  int textReads = 0;

  /// How many times the byte port was read.
  int bytesReads = 0;

  /// How many times a byte write reached the store.
  int writes = 0;

  /// Every port call, the total a refusal must leave at zero.
  int get portCalls => textReads + bytesReads + writes;
  @override
  AisetStorageCapabilities get capabilities => _inner.capabilities;

  @override
  Future<AisetStoredDocument> read() async {
    textReads++;
    return _inner.read();
  }

  @override
  Future<AisetCommitResult> compareAndSwap({
    required String expectedRevision,
    required String sourceText,
  }) => _inner.compareAndSwap(
    expectedRevision: expectedRevision,
    sourceText: sourceText,
  );

  @override
  Future<AisetCommitResult> createIfAbsent(String sourceText) =>
      _inner.createIfAbsent(sourceText);

  @override
  Future<AisetOpaqueDocument> readBytes() async {
    bytesReads++;
    return _inner.readBytes();
  }

  @override
  Future<AisetCommitResult> compareAndSwapBytes({
    required String expectedRevision,
    required List<int> bytes,
  }) async {
    writes++;
    return _inner.compareAndSwapBytes(
      expectedRevision: expectedRevision,
      bytes: bytes,
    );
  }

  @override
  Future<AisetCommitResult> createIfAbsentBytes(List<int> bytes) =>
      _inner.createIfAbsentBytes(bytes);
}

/// An opaque byte store that DOES promise a last-known-good
/// chain: the shape of the io adapter configured with a
/// backup chain, which reports [AisetStorageCapabilities.loadLkg]
/// `true`.
///
/// It exists because the capability flag is not a
/// gate. The case that uses it proves
/// `AisetService.loadLkg` refuses an opaque registration on its
/// own terms, before the flag, before the seam and before any
/// parse. The text port is delegated to the
/// memory store, so nothing about the bytes changes: only the
/// declared capability does.
final class _LkgCapableOpaqueStorage implements AisetStorage, AisetOpaqueStorage {
  /// Creates the store seeded with [bytes].
  _LkgCapableOpaqueStorage(List<int> bytes)
    : _inner = AisetMemoryOpaqueStorage(initialBytes: bytes);

  final AisetMemoryOpaqueStorage _inner;

  @override
  AisetStorageCapabilities get capabilities => AisetStorageCapabilities(
    mode: StorageMode.memory,
    persistent: false,
    conditionalWrite: true,
    crossContextConcurrency: false,
    sourcePreservation: true,
    backup: true,
    history: false,
    loadLkg: true,
    changeNotifications: false,
    validationAuthority: ValidationAuthority.none,
    supportsOpaque: true,
    note: 'an opaque adapter wired with a backup chain, as io does',
  );

  @override
  Future<AisetStoredDocument> read() => _inner.read();

  @override
  Future<AisetCommitResult> compareAndSwap({
    required String expectedRevision,
    required String sourceText,
  }) => _inner.compareAndSwap(
    expectedRevision: expectedRevision,
    sourceText: sourceText,
  );

  @override
  Future<AisetCommitResult> createIfAbsent(String sourceText) =>
      _inner.createIfAbsent(sourceText);

  @override
  Future<AisetOpaqueDocument> readBytes() => _inner.readBytes();

  @override
  Future<AisetCommitResult> compareAndSwapBytes({
    required String expectedRevision,
    required List<int> bytes,
  }) async => _inner.compareAndSwapBytes(
    expectedRevision: expectedRevision,
    bytes: bytes,
  );

  @override
  Future<AisetCommitResult> createIfAbsentBytes(List<int> bytes) =>
      _inner.createIfAbsentBytes(bytes);
}

/// An adapter that implements the byte port and does NOT
/// declare it: the capability row is the truth the
/// pipeline may use, so this store must never be
/// reached through [AisetService].
final class _UndeclaredOpaqueStorage
    implements AisetStorage, AisetOpaqueStorage {
  /// Creates the store; its bytes are irrelevant, it is never consulted.
  _UndeclaredOpaqueStorage() : _inner = AisetMemoryOpaqueStorage(absent: true);

  final AisetMemoryOpaqueStorage _inner;

  @override
  AisetStorageCapabilities get capabilities => AisetStorageCapabilities(
    mode: StorageMode.memory,
    persistent: false,
    conditionalWrite: true,
    crossContextConcurrency: false,
    sourcePreservation: true,
    backup: false,
    history: false,
    loadLkg: false,
    changeNotifications: false,
    validationAuthority: ValidationAuthority.none,
    note: 'an adapter that implements the byte port and forgets to say so',
  );

  @override
  Future<AisetStoredDocument> read() => _inner.read();

  @override
  Future<AisetCommitResult> compareAndSwap({
    required String expectedRevision,
    required String sourceText,
  }) => _inner.compareAndSwap(
    expectedRevision: expectedRevision,
    sourceText: sourceText,
  );

  @override
  Future<AisetCommitResult> createIfAbsent(String sourceText) =>
      _inner.createIfAbsent(sourceText);

  @override
  Future<AisetOpaqueDocument> readBytes() => _inner.readBytes();

  @override
  Future<AisetCommitResult> compareAndSwapBytes({
    required String expectedRevision,
    required List<int> bytes,
  }) => _inner.compareAndSwapBytes(
    expectedRevision: expectedRevision,
    bytes: bytes,
  );

  @override
  Future<AisetCommitResult> createIfAbsentBytes(List<int> bytes) =>
      _inner.createIfAbsentBytes(bytes);
}
