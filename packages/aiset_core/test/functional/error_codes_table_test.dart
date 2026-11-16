/// The eighteen stable codes of `SPEC.md` amendment 26, each produced
/// through a PUBLIC core surface and pinned against the executed
/// baseline's name→HTTP-status table.
///
/// Two failure modes this table exists to catch:
///
/// * **A dead code.** An entry of [AisetErrorCode.all] that no public
///   surface can produce is either a spec ambiguity or a production gap —
///   it must fail here, not ship silently. The anti-vacuity group asserts
///   the set is eighteen and that every code appears in at least one
///   REACHED cell; each cell additionally asserts the code IT observed,
///   so a cell producing the wrong code fails at the cell even if some
///   other cell happens to close the table.
/// * **A drifting contract.** The code strings and their HTTP statuses are
///   the transport half of the amendment-26 interface, carried over from the
///   baseline. They are pinned as static expectations, not read from Python at
///   run time — this file is hermetic like the rest of the directory (README).
///
/// ## Provenance of the pinned baseline table (executed 2026-11-15)
/// The name→status pairs in [kBaselineHttpStatus] were produced by ONE
/// execution against the read-only reference clone at commit
/// `d4adb45cff867811e69c7439f22a9df93b0d01a9` (porcelain empty before and
/// after; `PYTHONDONTWRITEBYTECODE=1` kept the clone free of bytecode
/// writes):
///
/// ```text
/// $ cd "$AISET_PYTHON_BASELINE"        # the reference clone, TEST.md
/// $ PYTHONDONTWRITEBYTECODE=1 PYTHONPATH=src .venv/bin/python -c \
///     "from aiset import errors; \
///      [print(k + '=' + str(v)) for k, v in sorted(errors.HTTP_STATUS.items())]"
/// ```
///
/// It printed exactly the eighteen pairs transcribed below. (The module
/// defines one string constant per code — there is no `CODE_TABLE`
/// mapping; `errors.HTTP_STATUS` IS the baseline's code→status table.)
/// Nothing here needs Python or `AISET_PYTHON_BASELINE` at run
/// time: the table is a static pin, and every reachability cell executes
/// in this process against `package:aiset_core`'s public API. (`$HOME`,
/// the repository path and the clone path are exactly what
/// `repository_hygiene_test.dart` forbids in tracked content, which is
/// why this record names the clone only through its
/// environment variable.)
///
/// ## What each cell asserts
/// (a) the named PUBLIC surface — a `aiset_core.dart` entry point: the
/// CST `parse`, the merge API, `compileDescriptor`, `AisetService`,
/// `runAisetBootstrap`, or the storage PORT as a host implements it
/// (`AisetStorage`, public per `SPEC.md` amendments 10/11/14) —
/// produces the code; (b) the code's constant string equals the baseline
/// spelling; (c) [AisetErrorCode.httpStatus] equals the baseline pin.
/// No cell drives an engine internal.
///
/// ## Why four cells script the storage port
/// `UNAUTHORIZED`, `LOCK_TIMEOUT`, `PAYLOAD_TOO_LARGE` and `NO_VALID_BACKUP`
/// are the PORT's vocabulary: they are produced by adapters, not
/// by the core's own rules — the shipped adapters throw exactly these
/// (`aiset_storage_io/lib/src/native_file_storage.dart`,
/// `aiset_storage_web/lib/src/web_local_storage_storage.dart`,
/// `aiset_storage_host/lib/src/host_bridge_storage.dart`). The core's public
/// surface reaches them by accepting an `AisetStorage` and letting the
/// failure travel: the cell proves the code SURVIVES the pipeline to the
/// caller and is CLASSIFIED correctly — an `UNAUTHORIZED` read is a
/// forbidden bootstrap read class and an `LOCK_TIMEOUT` one is unavailable,
/// never an absent document (STO-05). `test_utils/scripted_storage.dart` is
/// the in-tree helper for exactly this. All executed outcomes pinned
/// here were produced by probes against this tree (2026-11-15).
library;

import 'package:aiset_core/aiset_core.dart';
import 'package:test/test.dart';

import '../test_utils/scripted_storage.dart';

/// The baseline's `errors.HTTP_STATUS` at commit
/// `d4adb45cff867811e69c7439f22a9df93b0d01a9`, transcribed verbatim from the
/// execution recorded in the library doc comment. This is the expectation;
/// the test never reads Python to compare.
const Map<String, int> kBaselineHttpStatus = {
  'BAD_REQUEST': 400,
  'PARSE_ERROR': 400,
  'UNAUTHORIZED': 401,
  'FORBIDDEN': 403,
  'SECRET_ACCESS_DENIED': 403,
  'NOT_FOUND': 404,
  'NO_VALID_BACKUP': 404,
  'REVISION_CONFLICT': 409,
  'COMMENT_PRESERVATION_CONFLICT': 409,
  'PAYLOAD_TOO_LARGE': 413,
  'VALIDATION_ERROR': 422,
  'INVALID_DESCRIPTOR': 422,
  'REVISION_REQUIRED': 428,
  'CALLBACK_TIMEOUT': 504,
  'LOCK_TIMEOUT': 503,
  'STORAGE_ERROR': 500,
  'UNSUPPORTED_CAPABILITY': 501,
  'INTERNAL_ERROR': 500,
};

/// Each code string, spelled as the baseline spells it (the left
/// side is the public constant; the right side the wire name).
const Map<String, String> kCodeConstantToLiteral = {
  AisetErrorCode.badRequest: 'BAD_REQUEST',
  AisetErrorCode.parseError: 'PARSE_ERROR',
  AisetErrorCode.unauthorized: 'UNAUTHORIZED',
  AisetErrorCode.forbidden: 'FORBIDDEN',
  AisetErrorCode.notFound: 'NOT_FOUND',
  AisetErrorCode.revisionRequired: 'REVISION_REQUIRED',
  AisetErrorCode.revisionConflict: 'REVISION_CONFLICT',
  AisetErrorCode.commentPreservationConflict: 'COMMENT_PRESERVATION_CONFLICT',
  AisetErrorCode.payloadTooLarge: 'PAYLOAD_TOO_LARGE',
  AisetErrorCode.validationError: 'VALIDATION_ERROR',
  AisetErrorCode.invalidDescriptor: 'INVALID_DESCRIPTOR',
  AisetErrorCode.secretAccessDenied: 'SECRET_ACCESS_DENIED',
  AisetErrorCode.lockTimeout: 'LOCK_TIMEOUT',
  AisetErrorCode.callbackTimeout: 'CALLBACK_TIMEOUT',
  AisetErrorCode.noValidBackup: 'NO_VALID_BACKUP',
  AisetErrorCode.storageError: 'STORAGE_ERROR',
  AisetErrorCode.unsupportedCapability: 'UNSUPPORTED_CAPABILITY',
  AisetErrorCode.internalError: 'INTERNAL_ERROR',
};

/// The descriptor shared by the pipeline cells: a `live` int, a `live`
/// string and one secret — nothing else, so no cell's refusal is
/// some other rule's accident.
const String tableDescriptor = '''
{ descriptor_version: "1.0", project: "codes-table", config_version: "1",
  root: { type: "object",
    children: {
      port:  { type: "int", minimum: 1, maximum: 65535, apply: "live" },
      label: { type: "string", apply: "live" },
      tok:   { type: "string", secret: true, apply: "live" },
    } } }
''';

/// The valid stored document [tableDescriptor] governs.
const String tableSource = '{ port: 1, label: "a", tok: "shh" }\n';

/// [tableSource] with one byte changed — the external writer's edit for
/// the `REVISION_CONFLICT` cell.
const String tableEditedSource = '{ port: 2, label: "a", tok: "shh" }\n';

/// A source that parses and decodes but [tableDescriptor] REJECTS —
/// the invalid-on-disk document of the `NO_VALID_BACKUP` cell.
const String tableInvalidSource = '{ port: "not an int", label: "a", tok: "shh" }\n';

/// The stable code an exception of the public vocabulary carries:
/// [AisetFailure], the JSON5 source exceptions (whose base carries
/// `PARSE_ERROR`), [DescriptorException] (`INVALID_DESCRIPTOR`) and
/// [MergePreferenceError] (`BAD_REQUEST`) all expose one.
String? observableCode(Object error) {
  if (error is AisetFailure) return error.code;
  if (error is Json5SourceException) return error.code;
  if (error is DescriptorException) return error.code;
  if (error is MergePreferenceError) return error.code;
  return null;
}

/// One reached cell: the code the caller OBSERVED and the public surface
/// that produced it. A code is observed through a THROW (a
/// caller error of the exception API) or through a RESULT
/// VALUE (the staged write's rejection), never by reading an
/// internal.
typedef Receipt = ({String code, String surface});

/// Runs a public surface that must REJECT by throwing, and reports
/// the stable code the exception carried. [body] may be synchronous or
/// return a [Future] — the async pipeline surfaces its
/// caller errors through the returned future.
Future<Receipt> thrownBy(String surface, Object? Function() body) async {
  try {
    final result = body();
    if (result is Future) {
      await result;
    }
  } on Object catch (error) {
    return (code: observableCode(error) ?? '', surface: surface);
  }
  return (code: '', surface: '$surface (nothing was thrown)');
}

/// The code the write pipeline REPORTED as a value — `SPEC.md`
/// amendment 14: a staged rejection is a value, not an exception.
Receipt reported(AisetWriteResult result, String surface) =>
    (code: result.failure?.code ?? '', surface: surface);

/// A [Receipt] for a bootstrap run's failure.
Receipt bootReceipt(AisetBootstrapResult result, String surface) =>
    (code: result.failure?.code ?? '', surface: surface);

void main() {
  // The cells this table reached, filled as the individual tests run and
  // consumed by the anti-vacuity group declared last (the file's
  // tests run in declaration order). A code enters this map only as
  // the OBSERVED code of a receipt whose own cell had already asserted
  // that observed value, so a dead cell cannot contribute to it and a wrong
  // cell cannot silently reach another code.
  final reached = <String, List<String>>{};

  /// Records [receipt] under the code it OBSERVED and asserts that
  /// code is [expected]: each cell pins ITS contract, and the
  /// anti-vacuity group pins the CLOSURE of the table.
  void reach(Receipt receipt, String expected) {
    expect(receipt.code, equals(expected),
        reason: 'the public surface "${receipt.surface}" must produce $expected; '
            'it produced ${receipt.code.isEmpty ? '<nothing>' : receipt.code} '
            '(finding: the named surface is unreachable for this '
            'code, or it reaches a different one)');
    reached.putIfAbsent(receipt.code, () => []).add(receipt.surface);
  }

  // -- the static half: names and the baseline's status table -------------

  group('code names and the baseline HTTP table (static pins)', () {
    test('AisetErrorCode.all is the eighteen-code set, with no duplicates', () {
      expect(AisetErrorCode.all, hasLength(18));
      expect(AisetErrorCode.all.toSet(), hasLength(18));
    });

    test('every constant spells its baseline name', () {
      expect(kCodeConstantToLiteral.keys.toSet(), equals(AisetErrorCode.all.toSet()),
          reason: 'the pin table must cover exactly AisetErrorCode.all');
      for (final entry in kCodeConstantToLiteral.entries) {
        expect(entry.key, equals(entry.value), reason: 'constant for ${entry.value}');
      }
    });

    test('the httpStatus map matches the executed baseline table exactly', () {
      expect(AisetErrorCode.httpStatus.keys.toSet(), equals(AisetErrorCode.all.toSet()),
          reason: 'the Dart table must carry exactly the eighteen baseline codes');
      expect(AisetErrorCode.httpStatus, hasLength(18));
      for (final entry in kBaselineHttpStatus.entries) {
        expect(AisetErrorCode.httpStatus[entry.key], equals(entry.value),
            reason: '${entry.key}: the executed baseline (d4adb45, `errors.py` '
                '`HTTP_STATUS`) maps this code to ${entry.value}');
      }
    });

    test('statusOf answers the table and falls back to 500 for foreign codes', () {
      for (final entry in kBaselineHttpStatus.entries) {
        expect(AisetErrorCode.statusOf(entry.key), equals(entry.value));
      }
      // `SPEC.md` amendment 26: namespaced network/AI codes still produce a
      // status; the fallback is part of the interface.
      expect(AisetErrorCode.statusOf('AISET_NET.TIMEOUT'), equals(500));
      expect(AisetErrorCode.statusOf(''), equals(500));
      expect(AisetFailure(AisetErrorCode.badRequest, 'x').httpStatus, equals(400),
          reason: 'the failure exposes the same table to a transport');
    });
  });

  // -- the eighteen cells --------------------------------------------------

  test('PARSE_ERROR — the CST parse entry, and a load over a corrupt source', () async {
    // `parse` is the public JSON5 entry point of `aiset_core.dart`.
    reach(await thrownBy('parse("{}") (CST public entry)', () => parse('{')),
        AisetErrorCode.parseError);
    // The service surface reaches the same code through the port: a stored
    // document that no longer parses is refused with the parser's own code
    // (executed: `AisetService.load` over `'{ port: '` surfaces a
    // `Json5ParseException` whose `code` is `PARSE_ERROR`).
    final service = AisetService()
      ..register(AisetDocumentRegistration(
          documentId: 'cfg',
          storage: AisetMemoryStorage(initialText: '{ port: '),
          descriptorSource: tableDescriptor));
    reach(
        await thrownBy('AisetService.load over a corrupt stored document',
            () => service.load('cfg', principal: Principal.demo())),
        AisetErrorCode.parseError);
  });

  test('BAD_REQUEST — the merge API, the empty batch, the bootstrap parameter', () async {
    // The public merge entry, wire form of the preference check.
    reach(
        await thrownBy(
            'mergeLabeled(preference: "sideways") (public merge entry)',
            () =>
                mergeLabeled(<String, Object?>{}, <String, Object?>{}, preference: 'sideways')),
        AisetErrorCode.badRequest);
    // The pipeline's own argument rule.
    final storage = AisetMemoryStorage(initialText: tableSource);
    final service = AisetService()
      ..register(AisetDocumentRegistration(
          documentId: 'cfg', storage: storage, descriptorSource: tableDescriptor));
    final pair = (await service.load('cfg', principal: Principal.demo())).revisionPair;
    reach(
        reported(
            await service.applyOperations('cfg', const [],
                expected: pair, principal: Principal.demo()),
            'AisetService.applyOperations with an empty batch'),
        AisetErrorCode.badRequest);
    expect(storage.text, equals(tableSource), reason: 'a malformed batch stores nothing');
    // The bootstrap's parameter check (STO-06: no storage call yet).
    final bootStorage = ScriptedStorage();
    final boot = await runAisetBootstrap(AisetBootstrap(
      source: AisetBootstrapSourceMemory(bootStorage),
      documentId: '',
      principal: Principal.demo(),
      descriptorSource: tableDescriptor,
    ));
    expect(boot.outcome, equals(AisetBootstrapOutcome.invalidParameters));
    reach(bootReceipt(boot, 'AisetBootstrap.run with an empty document id'),
        AisetErrorCode.badRequest);
    expect(bootStorage.documentCalls, isZero,
        reason: 'a parameter rejection must not touch the document (STO-06)');
  });

  test('UNAUTHORIZED — the port vocabulary, surviving the pipeline and classifying', () async {
    // A host that reports an anonymous caller throws `UNAUTHORIZED`
    // from the read — this is exactly what `aiset_storage_host` does, and the
    // core surfaces it rather than recoding it.
    final service = AisetService()
      ..register(AisetDocumentRegistration(
          documentId: 'cfg',
          storage: ScriptedStorage(
              reads: [AisetFailure(AisetErrorCode.unauthorized, 'anonymous caller')]),
          descriptorSource: tableDescriptor));
    reach(
        await thrownBy('AisetService.load over a port that refuses the anonymous caller',
            () => service.load('cfg', principal: Principal.demo())),
        AisetErrorCode.unauthorized);
    // The bootstrap's own classification of the same read failure (amendment 11:
    // forbidden, not absent; no seed written — STO-05).
    final bootStorage = ScriptedStorage(
        reads: [AisetFailure(AisetErrorCode.unauthorized, 'anonymous caller')]);
    final boot = await runAisetBootstrap(AisetBootstrap(
      source: AisetBootstrapSourceMemory(bootStorage),
      documentId: 'cfg',
      principal: Principal.demo(),
      descriptorSource: tableDescriptor,
      seedText: tableSource,
    ));
    expect(boot.outcome, equals(AisetBootstrapOutcome.failed));
    expect(boot.readOutcome, equals(AisetStorageOutcome.forbidden),
        reason: 'an authorization failure is the forbidden class, never absence');
    reach(bootReceipt(boot, 'AisetBootstrap.run read classification'),
        AisetErrorCode.unauthorized);
    expect(bootStorage.count(ScriptedCall.createIfAbsent), isZero,
        reason: 'a refused read never authorizes a seed (STO-05)');
  });

  test('FORBIDDEN — the write permission and any read permission', () async {
    final storage = AisetMemoryStorage(initialText: tableSource);
    final service = AisetService()
      ..register(AisetDocumentRegistration(
          documentId: 'cfg', storage: storage, descriptorSource: tableDescriptor));
    final pair = (await service.load('cfg', principal: Principal.demo())).revisionPair;
    final noWrite = Principal.demo(id: 'w').withoutPermissions([AisetPermission.write]);
    final result = await service.setValue('cfg', '/port', '9',
        expected: pair, principal: noWrite);
    reach(reported(result, 'AisetService.applyOperations without settings_write'),
        AisetErrorCode.forbidden);
    expect(result.stored, isFalse);
    expect(storage.text, equals(tableSource), reason: 'a refusal stores nothing');
    // A thrown FORBIDDEN is the caller-error half of the same code: a read
    // permission is asked for before the store is touched.
    reach(
        await thrownBy(
            'AisetService.load with Principal.none',
            () => service.load('cfg', principal: Principal.none('n'))),
        AisetErrorCode.forbidden);
  });

  test('NOT_FOUND — unregistered id, absent document, undeclared path', () async {
    final service = AisetService();
    reach(
        await thrownBy('AisetService.registrationOf for a never-registered id',
            () => service.registrationOf('never-registered')),
        AisetErrorCode.notFound);
    service.register(AisetDocumentRegistration(
        documentId: 'absent',
        storage: AisetMemoryStorage(absent: true),
        descriptorSource: tableDescriptor));
    reach(
        await thrownBy(
            'AisetService.load for a confirmed-absent document',
            () => service.load('absent', principal: Principal.demo())),
        AisetErrorCode.notFound);
    service.register(AisetDocumentRegistration(
        documentId: 'cfg',
        storage: AisetMemoryStorage(initialText: tableSource),
        descriptorSource: tableDescriptor));
    reach(
        await thrownBy(
            'AisetService.get on a path the descriptor does not declare',
            () => service.get('cfg', '/zzz', principal: Principal.demo())),
        AisetErrorCode.notFound);
  });

  test('REVISION_REQUIRED and REVISION_CONFLICT — the pair gate and the confirmation',
      () async {
    final storage = AisetMemoryStorage(initialText: tableSource);
    final service = AisetService()
      ..register(AisetDocumentRegistration(
          documentId: 'cfg', storage: storage, descriptorSource: tableDescriptor));
    final pair = (await service.load('cfg', principal: Principal.demo())).revisionPair;
    reach(
        reported(
            await service.setValue('cfg', '/port', '9',
                expected: const RevisionPair(), principal: Principal.demo()),
            'AisetService.applyOperations with the expected pair absent'),
        AisetErrorCode.revisionRequired);
    storage.writeExternally(tableEditedSource);
    reach(
        reported(
            await service.setValue('cfg', '/port', '9',
                expected: pair, principal: Principal.demo()),
            'AisetService.applyOperations with a stale source revision'),
        AisetErrorCode.revisionConflict);
    expect(storage.text, equals(tableEditedSource),
        reason: 'a refused write must not replace the external edit');
    // The host-confirmation surface answers the same code for a revision
    // the store does not hold (thrown: it is a caller error).
    reach(
        await thrownBy(
            'AisetService.confirmApplied for a revision the store does not hold',
            () => service.confirmApplied('cfg', 'sha256:${'0' * 32}',
                principal: Principal.demo())),
        AisetErrorCode.revisionConflict);
    // The port's own conflict answer (an adapter that checked the revision and
    // lost) reports the same code as a value.
    final conflicting = ScriptedStorage(
      reads: [present(tableSource)],
      writeResult: const AisetCommitResult(AisetCommitStatus.revisionConflict,
          revision: 'sha256:elsewhere'),
    );
    final second = AisetService()
      ..register(AisetDocumentRegistration(
          documentId: 'cfg', storage: conflicting, descriptorSource: tableDescriptor));
    final secondPair = (await second.load('cfg', principal: Principal.demo())).revisionPair;
    reach(
        reported(
            await second.setValue('cfg', '/port', '9',
                expected: secondPair, principal: Principal.demo()),
            'AisetService.applyOperations over a CAS reporting revisionConflict'),
        AisetErrorCode.revisionConflict);
  });

  test('COMMENT_PRESERVATION_CONFLICT — a comment-losing splice is refused as a value',
      () async {
    // `// lead` belongs to `/e`'s member `x`; replacing the object with a value
    // that drops `x` would drop the comment, so the splice engine refuses and
    // the pipeline reports the code (`SPEC.md` amendments 3 and 26). Executed:
    // `failure.code == COMMENT_PRESERVATION_CONFLICT`, the detail names the
    // pointer `/e`, and the stored bytes are unchanged. A dry run
    // refuses with the same code (executed) — but the value cell is the
    // real write path.
    const commented = '{\n  port: 1,\n  label: "a",\n  tok: "s",\n'
        '  e: {\n    // lead\n    x: 1,\n  },\n}\n';
    const withE = '''
{ descriptor_version: "1.0", project: "codes-table", config_version: "1",
  root: { type: "object",
    children: {
      port:  { type: "int", minimum: 1, maximum: 65535, apply: "live" },
      label: { type: "string", apply: "live" },
      tok:   { type: "string", secret: true, apply: "live" },
      e:     { type: "object", apply: "live",
               children: { x: { type: "int" }, y: { type: "int" } } },
    } } }
''';
    final storage = AisetMemoryStorage(initialText: commented);
    final service = AisetService()
      ..register(AisetDocumentRegistration(
          documentId: 'cfg', storage: storage, descriptorSource: withE));
    final pair = (await service.load('cfg', principal: Principal.demo())).revisionPair;
    final result = await service.applyOperations(
      'cfg',
      [const AisetOperation(kind: AisetOperationKind.set, path: '/e', valueText: '{ y: 2 }')],
      expected: pair,
      principal: Principal.demo(),
    );
    reach(reported(result, 'AisetService.applyOperations with a comment-losing splice'),
        AisetErrorCode.commentPreservationConflict);
    expect(result.failure?.detail, contains('/e'));
    expect(result.stored, isFalse);
    expect(storage.text, equals(commented));
  });

  test('SECRET_ACCESS_DENIED — a no-read-secret principal gets neither value nor fragment',
      () async {
    final storage = AisetMemoryStorage(initialText: tableSource);
    final service = AisetService()
      ..register(AisetDocumentRegistration(
          documentId: 'cfg', storage: storage, descriptorSource: tableDescriptor));
    final noRead =
        Principal.demo(id: 's').withoutPermissions([AisetPermission.readSecret]);
    reach(
        await thrownBy(
            'AisetService.get into a secret subtree without settings_read_secret',
            () => service.get('cfg', '/tok', principal: noRead)),
        AisetErrorCode.secretAccessDenied);
    expect(storage.text, contains('shh'),
        reason: 'the refusal is about the view; the stored bytes stand');
  });

  test('VALIDATION_ERROR — a descriptor-constraint violation refuses the staged write',
      () async {
    final storage = AisetMemoryStorage(initialText: tableSource);
    final service = AisetService()
      ..register(AisetDocumentRegistration(
          documentId: 'cfg', storage: storage, descriptorSource: tableDescriptor));
    final pair = (await service.load('cfg', principal: Principal.demo())).revisionPair;
    final result =
        await service.setValue('cfg', '/port', '0', expected: pair, principal: Principal.demo());
    reach(reported(result, 'AisetService.setValue under `minimum: 1`'),
        AisetErrorCode.validationError);
    expect(result.stored, isFalse);
    expect(storage.text, equals(tableSource));
  });

  test('STORAGE_ERROR — a failed read, and a conditional write the store rejected', () async {
    // The port contract: a broken backend THROWS `STORAGE_ERROR` and the
    // pipeline never recodes it as absence (`SPEC.md` amendment 11, STO-05;
    // `storage.dart` documents exactly this).
    final service = AisetService()
      ..register(AisetDocumentRegistration(
          documentId: 'cfg',
          storage: ScriptedStorage(
              reads: [AisetFailure(AisetErrorCode.storageError, 'the backend is down')]),
          descriptorSource: tableDescriptor));
    reach(
        await thrownBy('AisetService.load over a port whose read fails',
            () => service.load('cfg', principal: Principal.demo())),
        AisetErrorCode.storageError);
    // A store that REFUSES the CAS (policy or capacity) answers
    // `STORAGE_ERROR` as the write's value failure.
    final refusing = ScriptedStorage(
      reads: [present(tableSource)],
      writeResult: const AisetCommitResult(AisetCommitStatus.rejected, detail: 'quota exhausted'),
    );
    final writer = AisetService()
      ..register(AisetDocumentRegistration(
          documentId: 'cfg', storage: refusing, descriptorSource: tableDescriptor));
    final pair = (await writer.load('cfg', principal: Principal.demo())).revisionPair;
    reach(
        reported(
            await writer.setValue('cfg', '/port', '9',
                expected: pair, principal: Principal.demo()),
            'AisetService.applyOperations over a rejected conditional write'),
        AisetErrorCode.storageError);
  });

  test('UNSUPPORTED_CAPABILITY — the single-writer gate, and a source that cannot create',
      () async {
    // A localStorage-shaped adapter — persistent, but with no
    // atomic conditional write — may not be written through unless the host
    // explicitly accepted the single-writer mode; the refusal is
    // `UNSUPPORTED_CAPABILITY` (`SPEC.md` amendment 10).
    final storage = NoCasStorage(tableSource);
    final service = AisetService()
      ..register(AisetDocumentRegistration(
          documentId: 'cfg', storage: storage, descriptorSource: tableDescriptor));
    final pair = (await service.load('cfg', principal: Principal.demo())).revisionPair;
    final result =
        await service.setValue('cfg', '/port', '9', expected: pair, principal: Principal.demo());
    reach(
        reported(result,
            'AisetService.applyOperations over an adapter declaring conditionalWrite: false'),
        AisetErrorCode.unsupportedCapability);
    expect(result.stored, isFalse);
    expect(storage.text, equals(tableSource), reason: 'the refusal must not write');

    // The bootstrap's first-run story on a source that CONFIRMS absence and
    // then refuses the create (the `aiset_service` profile's A45 shape):
    // `firstRunBlocked` with the code, and nothing written.
    final uncreatable = ScriptedStorage(
      reads: [absentFailure()],
      createThrows: AisetFailure(AisetErrorCode.unsupportedCapability,
          'this source cannot express an atomic first create'),
    );
    final boot = await runAisetBootstrap(AisetBootstrap(
      source: AisetBootstrapSourceMemory(uncreatable),
      documentId: 'cfg',
      principal: Principal.demo(),
      descriptorSource: tableDescriptor,
      seedText: tableSource,
    ));
    expect(boot.outcome, equals(AisetBootstrapOutcome.firstRunBlocked));
    reach(bootReceipt(boot, 'AisetBootstrap.run over a source that cannot create first'),
        AisetErrorCode.unsupportedCapability);
    expect(uncreatable.writeTexts, isEmpty);
  });

  test('CALLBACK_TIMEOUT — a pre-commit probe past its bound', () async {
    // The bound is a constructor parameter and the probe runs BEFORE the
    // commit; its overrun is reported as the write's value failure
    // (`SPEC.md` amendment 9). The 250 ms delay against a 20 ms
    // bound is the same ratio the pipeline corpus uses (400 ms against 50 ms),
    // so the bound cannot be accidentally met.
    final storage = AisetMemoryStorage(initialText: tableSource);
    final service = AisetService(callbackTimeout: const Duration(milliseconds: 20))
      ..register(AisetDocumentRegistration(
          documentId: 'cfg', storage: storage, descriptorSource: tableDescriptor));
    service.onProbeChanges((before, after, paths) async {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      return null;
    });
    final pair = (await service.load('cfg', principal: Principal.demo())).revisionPair;
    final result =
        await service.setValue('cfg', '/port', '9', expected: pair, principal: Principal.demo());
    reach(reported(result, 'AisetService.applyOperations with a slow pre-commit probe'),
        AisetErrorCode.callbackTimeout);
    expect(result.stored, isFalse);
    expect(storage.text, equals(tableSource), reason: 'a timed-out probe never commits');
  });

  test('INTERNAL_ERROR — the library reports its OWN bug with this code, as a value', () async {
    // A host callback that throws outside its contract is the pipeline's
    // problem to absorb: the write answers `INTERNAL_ERROR` with the exception
    // TYPE in the detail (never a value), and the stored bytes stand.
    // Executed: a probe throwing `StateError` produces
    // `failure.code == INTERNAL_ERROR` with `detail == 'StateError'`.
    final storage = AisetMemoryStorage(initialText: tableSource);
    final service = AisetService()
      ..register(AisetDocumentRegistration(
          documentId: 'cfg', storage: storage, descriptorSource: tableDescriptor));
    service.onProbeChanges((before, after, paths) async => throw StateError('boom'));
    final pair = (await service.load('cfg', principal: Principal.demo())).revisionPair;
    final result =
        await service.setValue('cfg', '/port', '9', expected: pair, principal: Principal.demo());
    reach(reported(result, 'AisetService.applyOperations with a throwing probe'),
        AisetErrorCode.internalError);
    expect(result.failure?.detail, equals('StateError'),
        reason: 'the detail names the exception type and no configured value');
    expect(result.stored, isFalse);
    expect(storage.text, equals(tableSource));
  });

  test('INVALID_DESCRIPTOR — the compile entry, and a bootstrap that never touches storage',
      () async {
    reach(
        await thrownBy(
            'compileDescriptor with an unknown type',
            () => compileDescriptor(
                '{ descriptor_version: "1.0", root: { type: "nope" } }')),
        AisetErrorCode.invalidDescriptor);
    // `SPEC.md` amendment 11 / STO-06: the descriptor is checked from the
    // PARAMETERS before the first storage call. Executed: invalidParameters
    // with `INVALID_DESCRIPTOR` and zero document reads.
    final storage = ScriptedStorage();
    final boot = await runAisetBootstrap(AisetBootstrap(
      source: AisetBootstrapSourceMemory(storage),
      documentId: 'cfg',
      principal: Principal.demo(),
      descriptorSource: '{ descriptor_version: "1.0", root: { type: "object",'
          ' children: { p: { type: "int", minimum: "x" } } } }',
    ));
    expect(boot.outcome, equals(AisetBootstrapOutcome.invalidParameters));
    reach(bootReceipt(boot, 'AisetBootstrap.run with a descriptor that does not compile'),
        AisetErrorCode.invalidDescriptor);
    expect(storage.documentCalls, isZero,
        reason: 'a parameter rejection must not touch the document (STO-06)');
  });

  test('NO_VALID_BACKUP — the bootstrap with no reachable fallback', () async {
    // LKG-01 (`SPEC.md` amendment 11): an invalid current source consults the
    // storage owner's seam, and a seam that reports no backup is
    // `NO_VALID_BACKUP` — never an empty success, never an overwrite of the
    // broken bytes. Executed against a store whose read answers
    // present-but-invalid for [tableDescriptor] and whose capabilities
    // declare `loadLkg: true`.
    final storage = ScriptedStorage(
      capabilities: kLkgCaps,
      reads: [present(tableInvalidSource)],
    );
    final boot = await runAisetBootstrap(AisetBootstrap(
      source: AisetBootstrapSourceMemory(storage),
      documentId: 'cfg',
      principal: Principal.demo(),
      descriptorSource: tableDescriptor,
      lastKnownGood: () async =>
          throw AisetFailure(AisetErrorCode.noValidBackup, 'no backups exist'),
    ));
    expect(boot.outcome, equals(AisetBootstrapOutcome.failed));
    reach(bootReceipt(boot, 'AisetBootstrap.run with a backup-less last-known-good seam'),
        AisetErrorCode.noValidBackup);
    expect(storage.count(ScriptedCall.compareAndSwap), isZero,
        reason: 'a recovery failure never rewrites the invalid source');
    expect(storage.count(ScriptedCall.createIfAbsent), isZero);
  });

  test('PAYLOAD_TOO_LARGE — the adapter capacity refusal reaches the caller as itself',
      () async {
    // A capacity refusal is the ADAPTER's vocabulary (`SPEC.md` amendment
    // 10: a missing capability is reported as missing, never hidden): the
    // native-file and both web adapters throw `PAYLOAD_TOO_LARGE` over a size
    // cap and the pipeline surfaces the code instead of recoding it as
    // `STORAGE_ERROR`. Executed through the public port with a scripted CAS
    // throw, exactly the adapter's shape.
    final storage = ScriptedStorage(
      reads: [present(tableSource)],
      writeThrows: AisetFailure(AisetErrorCode.payloadTooLarge, 'over the size cap'),
    );
    final service = AisetService()
      ..register(AisetDocumentRegistration(
          documentId: 'cfg', storage: storage, descriptorSource: tableDescriptor));
    final pair = (await service.load('cfg', principal: Principal.demo())).revisionPair;
    reach(
        await thrownBy(
            'AisetService.applyOperations over a store throwing the capacity refusal',
            () => service.setValue('cfg', '/port', '9',
                expected: pair, principal: Principal.demo())),
        AisetErrorCode.payloadTooLarge);
  });

  test('LOCK_TIMEOUT — the port lock answer survives read and write, and classifies', () async {
    // The io adapter's sidecar lock and the host bridge's lock answer
    // `LOCK_TIMEOUT` through the port; both the read path and the write path
    // must surface the code itself, and the bootstrap must classify it
    // as UNAVAILABLE — never as an absent document that a seed may
    // overwrite (`SPEC.md` amendment 11, STO-05).
    final reader = AisetService()
      ..register(AisetDocumentRegistration(
          documentId: 'cfg',
          storage: ScriptedStorage(
              reads: [AisetFailure(AisetErrorCode.lockTimeout, 'the lock is held elsewhere')]),
          descriptorSource: tableDescriptor));
    reach(
        await thrownBy('AisetService.load over a port whose lock timed out',
            () => reader.load('cfg', principal: Principal.demo())),
        AisetErrorCode.lockTimeout);

    final writeLocked = ScriptedStorage(
      reads: [present(tableSource)],
      writeThrows: AisetFailure(AisetErrorCode.lockTimeout, 'the lock is held elsewhere'),
    );
    final writer = AisetService()
      ..register(AisetDocumentRegistration(
          documentId: 'cfg', storage: writeLocked, descriptorSource: tableDescriptor));
    final pair = (await writer.load('cfg', principal: Principal.demo())).revisionPair;
    reach(
        await thrownBy(
            'AisetService.applyOperations over a store throwing the lock refusal',
            () => writer.setValue('cfg', '/port', '9',
                expected: pair, principal: Principal.demo())),
        AisetErrorCode.lockTimeout);

    // The bootstrap classification over the same port answer.
    final bootStorage = ScriptedStorage(
        reads: [AisetFailure(AisetErrorCode.lockTimeout, 'the lock is held elsewhere')]);
    final boot = await runAisetBootstrap(AisetBootstrap(
      source: AisetBootstrapSourceMemory(bootStorage),
      documentId: 'cfg',
      principal: Principal.demo(),
      descriptorSource: tableDescriptor,
      seedText: tableSource,
    ));
    expect(boot.readOutcome, equals(AisetStorageOutcome.unavailable),
        reason: 'STO-05: a lock timeout is unavailable, never absent');
    expect(bootStorage.count(ScriptedCall.createIfAbsent), isZero,
        reason: 'an unconfirmed state never licenses a seed write');
  });

  // -- the table assertions ------------------------------------------------

  test('every reached cell matches its code, its literal and the status pin',
      () {
    // Belt for the cells: a receipt can only have been recorded
    // under a base code, and every base code's status must be the
    // baseline's.
    expect(reached.keys, everyElement(isIn(AisetErrorCode.all)));
    for (final code in reached.keys) {
      expect(kCodeConstantToLiteral, contains(code));
      expect(AisetErrorCode.httpStatus[code], equals(kBaselineHttpStatus[code]),
          reason: '$code: reached through ${reached[code]!.join(', ')}');
    }
  });

  group('anti-vacuity', () {
    test('all eighteen codes are reached through at least one public surface', () {
      final unreached = [
        for (final code in AisetErrorCode.all)
          if ((reached[code] ?? const []).isEmpty) code,
      ];
      expect(
        unreached,
        isEmpty,
        reason: 'these base codes have NO public surface that produced them — '
            'a spec ambiguity or a production gap (FINDING, not a silent pass): '
            '${unreached.join(', ')}',
      );
      expect(reached.length, equals(18), reason: 'the reached set has extra members');
    });

    test('the table drove at least one cell per code and covers exactly the base set', () {
      expect(reached.keys.toSet(), equals(AisetErrorCode.all.toSet()),
          reason: 'the reached set must be exactly AisetErrorCode.all');
      expect(reached.values.expand((s) => s).length, greaterThanOrEqualTo(18));
    });
  });
}

/// The capabilities of a store WITH a backup chain the bootstrap may
/// consult (`loadLkg: true`), shaped like a persistent local adapter's
/// declaration but in the memory MODE, because [AisetBootstrapSourceMemory]
/// names that mode and amendment 10 forbids a hidden substitution.
const AisetStorageCapabilities kLkgCaps = AisetStorageCapabilities(
  mode: StorageMode.memory,
  persistent: false,
  conditionalWrite: true,
  crossContextConcurrency: false,
  sourcePreservation: true,
  backup: true,
  history: false,
  loadLkg: true,
  changeNotifications: false,
  note: 'scripted store: memory mode with a backup chain',
);

/// A persistent local port with NO atomic conditional write — the exact
/// capability shape of `AisetStorageCapabilities.webLocalStorage`, delivered
/// here without a browser, because the pipeline's refusal is driven by the
/// DECLARATION and the core's own port accepts any host
/// implementation of it (`SPEC.md` amendment 10).
final class NoCasStorage implements AisetStorage {
  NoCasStorage(this.text);

  String text;

  @override
  AisetStorageCapabilities get capabilities => AisetStorageCapabilities.webLocalStorage;

  @override
  Future<AisetStoredDocument> read() async => AisetStoredDocument(
      sourceText: text, revision: sourceRevisionOfText(text), loadedFrom: 'local');

  @override
  Future<AisetCommitResult> compareAndSwap({
    required String expectedRevision,
    required String sourceText,
  }) async =>
      throw AisetFailure(
          AisetErrorCode.unsupportedCapability, 'this store has no atomic compare-and-swap');

  @override
  Future<AisetCommitResult> createIfAbsent(String sourceText) async {
    text = sourceText;
    return AisetCommitResult(AisetCommitStatus.committed,
        revision: sourceRevisionOfText(sourceText));
  }
}
