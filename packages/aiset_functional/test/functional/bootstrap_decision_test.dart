/// The amendment-11 bootstrap decision table, executed against the
/// REAL adapters (stage-2 functional pass; acceptance STO-05, STO-06).
///
/// The unit suite (`aiset_core/test/bootstrap_*_test.dart`) proves the
/// decision order with a scripted storage. That is a different claim: a
/// script says "GIVEN this read answer the bootstrap decides thus", while the
/// load-bearing risk in the product is whether each adapter actually
/// ANSWERS with the class the bootstrap assumes, and whether a class an
/// adapter cannot express is invented anyway. This file drives every
/// outcome class through a real backend — a temp-directory file, both Web
/// fakes, a scripted host behind the real `AisetHostBridgeStorage`, and both
/// remote profiles against their stateful fake servers — and pins per cell:
/// the documented `AisetBootstrapOutcome` and read class, the stable failure
/// code, the exact note list, the EXACT port call counts, and the bytes the
/// backend is left holding.
///
/// The three claims the matrix exists to hold:
///
/// * **A failed read is never an absent document** (`SPEC.md` amendment 11,
///   STO-05): in every `unavailable` and `forbidden` cell `createIfAbsent`
///   was called ZERO times, and in EVERY cell of the table `compareAndSwap`
///   was called zero times — no bootstrap class ever writes over what it
///   just read.
/// * **A seed goes through `createIfAbsent` exactly once, verbatim** — never
///   through a conditional write.
/// * **A source that cannot express a first-run create says so** (the A45
///   finding in `aiset_remote`): the `aiset_service` profile's read of an
///   absent document answers the same `STORAGE_ERROR` an unreadable one
///   does, so the bootstrap classifies it `unavailable` and touches nothing
///   at all; a host without an atomic create — the real
///   `AisetHostOptionalCreate` mixin — lands on `firstRunBlocked` with the
///   out-of-band guidance after exactly one refused create.
///
/// `forbidden` is deliberately absent from the memory, file and Web groups:
/// those backends have no access control at the port, so there is no such read
/// to answer — and a file cell proves the bootstrap does NOT manufacture a
/// refusal out of an OS error (EACCES classifies as UNAVAILABLE). The class
/// is exercised through every adapter that CAN produce it: the host's
/// structured refusal and its thrown `FORBIDDEN`, and both remote profiles'
/// 403.
///
/// ## Provenance (executed probes, 2026-11-14, 7a7d6ef + dirty 2E tree)
/// Every expected value came from running the matrix in
/// `/tmp/dev-probe/t2c/probe/bin/probe{2,3,5,8,9,10,11,12}.dart`, never from
/// reading production source. Hermetic: no Python, no
/// `AISET_PYTHON_BASELINE`, no browser — the Web adapters run on this
/// aggregator's fakes, and the remote profiles on the stateful fake
/// servers this aggregator already hosts.
///
/// 53 matrix cells (memory 5, native file 8, localStorage 8,
/// IndexedDB 7, host bridge 11, `aiset_service` 6, `document_api` 8), plus
/// the A45, unavailable/LKG/revision groups.
library;

import 'dart:convert';
import 'dart:io';

import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_remote/aiset_remote.dart';
import 'package:aiset_storage_host/aiset_storage_host.dart';
import 'package:aiset_storage_io/aiset_storage_io.dart';
import 'package:aiset_storage_web/aiset_storage_web.dart';
import 'package:test/test.dart';

import 'fakes/fake_document_server.dart';
import 'fakes/fake_indexed_db.dart';
import 'fakes/fake_local_storage.dart';
import 'fakes/fake_smart_server.dart';

/// The descriptor every cell validates against.
const String bootDescriptor =
    '{ descriptor_version: "1.0", root: { type: "object", children: {'
    ' volume: { type: "int" }, voice: { type: "string" } } } }';

/// A document the descriptor accepts.
const String bootValid = '{ volume: 3, voice: "amy" }';

/// A document that parses and is then rejected by the descriptor: the
/// `present_invalid` half of amendment 11's read table.
const String bootDescriptorInvalid = '{ volume: "loud", voice: "amy" }';

/// UTF-8 text that is not JSON5: a present document nobody can interpret.
const String bootUnparsable = '{{{{ not a document';

/// The seed a first run offers.
const String bootSeed = '{ volume: 1, voice: "bo" }';

/// A second seed, used only to prove a converged race stores ONE of
/// the two and never a merge of them.
const String bootSeedOther = '{ volume: 2, voice: "zoe" }';

/// The opaque token the host cells hand out (`SPEC.md` amendment 10: a host
/// token is a token; the library never parses or replaces it).
const String hostToken = 'host-row-7';

/// The localStorage key of the Web cells.
const String lsKey = 'aiset/ns/cfg';

/// The IndexedDB document key of the Web cells.
const String idbKey = 'cfg';

void main() {
  group('memory', () {
    runMatrix('memory', [
      Cell('present-valid → loaded', _memory(bootValid),
          outcome: AisetBootstrapOutcome.loaded,
          read: AisetStorageOutcome.presentValid,
          reads: 1,
          stored: bootValid),
      Cell('present-invalid → failed; the bytes stand, no seed is written',
          _memory(bootDescriptorInvalid),
          outcome: AisetBootstrapOutcome.failed,
          read: AisetStorageOutcome.presentInvalid,
          code: AisetErrorCode.storageError,
          notes: [AisetBootstrapNote.lkgNotConsulted],
          reads: 1,
          stored: bootDescriptorInvalid),
      Cell('absent + seed → seeded through createIfAbsent, once', _memory(null),
          outcome: AisetBootstrapOutcome.seeded,
          read: AisetStorageOutcome.absent,
          reads: 2,
          creates: 1,
          stored: bootSeed,
          seed: bootSeed),
      Cell('absent + no seed → startedEmpty with nothing written', _memory(null),
          outcome: AisetBootstrapOutcome.startedEmpty,
          read: AisetStorageOutcome.absent,
          reads: 1,
          notes: [AisetBootstrapNote.emptyNotStored]),
      Cell('unparsable source → the invalid class, never absence',
          _memory(bootUnparsable),
          outcome: AisetBootstrapOutcome.failed,
          read: AisetStorageOutcome.invalid,
          code: AisetErrorCode.storageError,
          notes: [AisetBootstrapNote.lkgNotConsulted],
          reads: 1,
          stored: bootUnparsable),
    ]);
  });

  group('native file (real temp directory)', () {
    runMatrix('native_file', [
      Cell('present-valid → loaded', _io(bootValid),
          outcome: AisetBootstrapOutcome.loaded,
          read: AisetStorageOutcome.presentValid,
          reads: 1,
          stored: bootValid),
      Cell('present-invalid → failed with the file untouched',
          _io(bootDescriptorInvalid),
          outcome: AisetBootstrapOutcome.failed,
          read: AisetStorageOutcome.presentInvalid,
          code: AisetErrorCode.storageError,
          notes: [AisetBootstrapNote.lkgNotConsulted],
          reads: 1,
          stored: bootDescriptorInvalid),
      Cell('absent + seed → the file now holds the seed verbatim', _io(null),
          outcome: AisetBootstrapOutcome.seeded,
          read: AisetStorageOutcome.absent,
          reads: 2,
          creates: 1,
          stored: bootSeed,
          seed: bootSeed),
      Cell('absent + no seed → startedEmpty and NO FILE is created', _io(null),
          outcome: AisetBootstrapOutcome.startedEmpty,
          read: AisetStorageOutcome.absent,
          reads: 1,
          notes: [AisetBootstrapNote.emptyNotStored]),
      Cell('unparsable bytes → invalid, and the note says no seam',
          _io(bootUnparsable),
          outcome: AisetBootstrapOutcome.failed,
          read: AisetStorageOutcome.invalid,
          code: AisetErrorCode.storageError,
          notes: [AisetBootstrapNote.lkgNotConsulted],
          reads: 1,
          stored: bootUnparsable),
      Cell('non-UTF-8 bytes → UNAVAILABLE, not invalid: the adapter cannot '
          'name the cause, so the safe class wins; the file bytes stand',
          _ioRaw(const [0xFF, 0xFE, 0x41, 0x42]),
          outcome: AisetBootstrapOutcome.failed,
          read: AisetStorageOutcome.unavailable,
          code: AisetErrorCode.storageError,
          reads: 1,
          bytes: 'fffe4142'),
      Cell('a directory at the document path → unavailable, zero creates',
          _ioIsDirectory(),
          outcome: AisetBootstrapOutcome.failed,
          read: AisetStorageOutcome.unavailable,
          code: AisetErrorCode.storageError,
          reads: 1),
      Cell('an unreadable file (EACCES) is UNAVAILABLE — the bootstrap does '
          'not invent a FORBIDDEN the file port cannot express',
          _ioUnreadable(),
          outcome: AisetBootstrapOutcome.failed,
          read: AisetStorageOutcome.unavailable,
          code: AisetErrorCode.storageError,
          reads: 1,
          hasStored: false),
    ]);
  });

  group('web localStorage (fake backend)', () {
    runMatrix('web_local_storage', [
      Cell('present-valid → loaded', _ls(_envelope(bootValid)),
          outcome: AisetBootstrapOutcome.loaded,
          read: AisetStorageOutcome.presentValid,
          reads: 1,
          stored: bootValid),
      Cell('present-invalid → failed, envelope untouched',
          _ls(_envelope(bootDescriptorInvalid)),
          outcome: AisetBootstrapOutcome.failed,
          read: AisetStorageOutcome.presentInvalid,
          code: AisetErrorCode.storageError,
          notes: [AisetBootstrapNote.lkgNotConsulted],
          reads: 1,
          stored: bootDescriptorInvalid),
      Cell('absent + seed → seeded into one consistent envelope',
          _ls(<String, String>{}),
          outcome: AisetBootstrapOutcome.seeded,
          read: AisetStorageOutcome.absent,
          reads: 2,
          creates: 1,
          stored: bootSeed,
          seed: bootSeed),
      Cell('absent + no seed → startedEmpty, the origin stays empty',
          _ls(<String, String>{}),
          outcome: AisetBootstrapOutcome.startedEmpty,
          read: AisetStorageOutcome.absent,
          reads: 1,
          notes: [AisetBootstrapNote.emptyNotStored]),
      Cell('blocked storage (the platform SecurityError) → UNAVAILABLE, so '
          'no seed over a document that is merely unreachable',
          _ls(_envelope(bootValid), available: false),
          outcome: AisetBootstrapOutcome.failed,
          read: AisetStorageOutcome.unavailable,
          code: AisetErrorCode.storageError,
          reads: 1,
          stored: bootValid),
      Cell('a corrupt envelope → unavailable: this adapter puts no '
          'invalid-on-source marker on the wire, and the key still holds '
          'exactly the broken value', _lsRaw('NOT AN ENVELOPE'),
          outcome: AisetBootstrapOutcome.failed,
          read: AisetStorageOutcome.unavailable,
          code: AisetErrorCode.storageError,
          reads: 1,
          container: 'NOT AN ENVELOPE'),
      Cell('an envelope without a revision token → unavailable, never a '
          'locally computed revision; the container is left as it was',
          _lsRaw('{"v":1,"text":"{ volume: 3 }"}'),
          outcome: AisetBootstrapOutcome.failed,
          read: AisetStorageOutcome.unavailable,
          code: AisetErrorCode.storageError,
          reads: 1,
          container: '{"v":1,"text":"{ volume: 3 }"}'),
      Cell('a quota refusal on the create is reported as a failure and '
          'the create is NOT repeated', _ls(<String, String>{}, quota: 4),
          outcome: AisetBootstrapOutcome.failed,
          read: AisetStorageOutcome.absent,
          code: AisetErrorCode.storageError,
          reads: 1,
          creates: 1,
          seed: bootSeed),
    ]);
  });

  group('web IndexedDB (fake backend)', () {
    runMatrix('web_indexed_db', [
      Cell('present-valid → loaded', _idb(_idbEnvelope(bootValid)),
          outcome: AisetBootstrapOutcome.loaded,
          read: AisetStorageOutcome.presentValid,
          reads: 1,
          stored: bootValid),
      Cell('present-invalid → failed', _idb(_idbEnvelope(bootDescriptorInvalid)),
          outcome: AisetBootstrapOutcome.failed,
          read: AisetStorageOutcome.presentInvalid,
          code: AisetErrorCode.storageError,
          notes: [AisetBootstrapNote.lkgNotConsulted],
          reads: 1,
          stored: bootDescriptorInvalid),
      Cell('absent + seed → seeded', _idb(<String, String>{}),
          outcome: AisetBootstrapOutcome.seeded,
          read: AisetStorageOutcome.absent,
          reads: 2,
          creates: 1,
          stored: bootSeed,
          seed: bootSeed),
      Cell('absent + no seed → startedEmpty with no record written',
          _idb(<String, String>{}),
          outcome: AisetBootstrapOutcome.startedEmpty,
          read: AisetStorageOutcome.absent,
          reads: 1,
          notes: [AisetBootstrapNote.emptyNotStored]),
      Cell('a REFUSED get is unavailable, never an absent key',
          _idb(_idbEnvelope(bootValid), failGet: true),
          outcome: AisetBootstrapOutcome.failed,
          read: AisetStorageOutcome.unavailable,
          code: AisetErrorCode.storageError,
          reads: 1,
          stored: bootValid),
      Cell('no store at all → unavailable',
          _idb(<String, String>{}, available: false),
          outcome: AisetBootstrapOutcome.failed,
          read: AisetStorageOutcome.unavailable,
          code: AisetErrorCode.storageError,
          reads: 1),
      Cell('a container that is not an envelope → unavailable, and the '
          'record still holds the broken bytes',
          _idbRaw(bootUnparsable),
          outcome: AisetBootstrapOutcome.failed,
          read: AisetStorageOutcome.unavailable,
          code: AisetErrorCode.storageError,
          reads: 1,
          container: bootUnparsable),
    ]);
  });

  group('host bridge (real AisetHostBridgeStorage over a scripted host)', () {
    runMatrix('host_api', [
      Cell('present-valid → loaded with the host token verbatim',
          _host(present: bootValid),
          outcome: AisetBootstrapOutcome.loaded,
          read: AisetStorageOutcome.presentValid,
          reads: 1,
          stored: bootValid),
      Cell('present-invalid → failed, lkg-not-consulted (this host declares '
          'no backup)', _host(present: bootDescriptorInvalid),
          outcome: AisetBootstrapOutcome.failed,
          read: AisetStorageOutcome.presentInvalid,
          code: AisetErrorCode.storageError,
          notes: [AisetBootstrapNote.lkgNotConsulted],
          reads: 1,
          stored: bootDescriptorInvalid),
      Cell('absent + a host WITHOUT an atomic create → firstRunBlocked', _host(),
          outcome: AisetBootstrapOutcome.firstRunBlocked,
          read: AisetStorageOutcome.absent,
          code: AisetErrorCode.unsupportedCapability,
          reads: 1,
          creates: 1,
          seed: bootSeed),
      Cell('absent + a host WITH an atomic create → seeded',
          _host(capableCreate: true),
          outcome: AisetBootstrapOutcome.seeded,
          read: AisetStorageOutcome.absent,
          reads: 2,
          creates: 1,
          stored: bootSeed,
          seed: bootSeed),
      Cell('confirmed absence with no seed → startedEmpty, zero creates', _host(),
          outcome: AisetBootstrapOutcome.startedEmpty,
          read: AisetStorageOutcome.absent,
          reads: 1,
          notes: [AisetBootstrapNote.emptyNotStored]),
      Cell('host read failure → unavailable',
          _host(readFailure: 'the host backend is down', held: bootValid),
          outcome: AisetBootstrapOutcome.failed,
          read: AisetStorageOutcome.unavailable,
          code: AisetErrorCode.storageError,
          reads: 1,
          stored: bootValid),
      Cell('host invalid answer → invalid: the bridge is the one adapter '
          'that carries the classification marker',
          _host(invalid: 'corrupt envelope', held: bootValid),
          outcome: AisetBootstrapOutcome.failed,
          read: AisetStorageOutcome.invalid,
          code: AisetErrorCode.storageError,
          notes: [AisetBootstrapNote.lkgNotConsulted],
          reads: 1,
          stored: bootValid),
      Cell('host refusal → forbidden, never absence',
          _host(forbidden: 'the caller is not allowed here', held: bootValid),
          outcome: AisetBootstrapOutcome.failed,
          read: AisetStorageOutcome.forbidden,
          code: AisetErrorCode.forbidden,
          reads: 1,
          stored: bootValid),
      Cell('a host that throws STORAGE_ERROR is unavailable, not absent',
          _host(throwCode: AisetErrorCode.storageError, held: bootValid),
          outcome: AisetBootstrapOutcome.failed,
          read: AisetStorageOutcome.unavailable,
          code: AisetErrorCode.storageError,
          reads: 1,
          stored: bootValid),
      Cell('a host that throws outside its contract is unavailable',
          _host(throwRaw: true, held: bootValid),
          outcome: AisetBootstrapOutcome.failed,
          read: AisetStorageOutcome.unavailable,
          code: AisetErrorCode.storageError,
          reads: 1,
          stored: bootValid),
      Cell('a present document WITHOUT a token is unavailable — the bridge '
          'never invents one', _host(present: bootValid, token: ''),
          outcome: AisetBootstrapOutcome.failed,
          read: AisetStorageOutcome.unavailable,
          code: AisetErrorCode.storageError,
          reads: 1,
          stored: bootValid),
    ]);
  });

  group('remote aiset_service profile (stateful fake backend)', () {
    runMatrix('remote_aiset_service', [
      Cell('present-valid → loaded', _service(present: bootValid),
          outcome: AisetBootstrapOutcome.loaded,
          read: AisetStorageOutcome.presentValid,
          reads: 1,
          stored: bootValid),
      Cell('an absent document answers 500 STORAGE_ERROR → UNAVAILABLE with '
          'ZERO creates: the A45 trap, closed at the decision', _service(),
          outcome: AisetBootstrapOutcome.failed,
          read: AisetStorageOutcome.unavailable,
          code: AisetErrorCode.storageError,
          reads: 1,
          seed: bootSeed),
      Cell('present-invalid → failed (no seam wired)',
          _service(present: bootDescriptorInvalid),
          outcome: AisetBootstrapOutcome.failed,
          read: AisetStorageOutcome.presentInvalid,
          code: AisetErrorCode.storageError,
          notes: [AisetBootstrapNote.lkgNotConsulted],
          reads: 1,
          stored: bootDescriptorInvalid),
      Cell('transport down → unavailable', _service(present: bootValid, down: true),
          outcome: AisetBootstrapOutcome.failed,
          read: AisetStorageOutcome.unavailable,
          code: AisetErrorCode.storageError,
          reads: 1,
          stored: bootValid),
      Cell('403 → forbidden', _service(present: bootValid, forbidden: true),
          outcome: AisetBootstrapOutcome.failed,
          read: AisetStorageOutcome.forbidden,
          code: AisetErrorCode.forbidden,
          reads: 1,
          stored: bootValid),
      Cell('present-but-corrupt on the server → UNAVAILABLE: this profile '
          'never claims the invalid class it cannot tell apart',
          _service(corrupt: true),
          outcome: AisetBootstrapOutcome.failed,
          read: AisetStorageOutcome.unavailable,
          code: AisetErrorCode.storageError,
          reads: 1,
          stored: bootUnparsable),
    ]);
  });

  group('remote document_api profile (stateful fake byte store)', () {
    runMatrix('remote_document_api', [
      Cell('present-valid → loaded with the served ETag', _docApi(bootValid),
          outcome: AisetBootstrapOutcome.loaded,
          read: AisetStorageOutcome.presentValid,
          reads: 1,
          stored: bootValid),
      Cell('present-invalid → failed', _docApi(bootDescriptorInvalid),
          outcome: AisetBootstrapOutcome.failed,
          read: AisetStorageOutcome.presentInvalid,
          code: AisetErrorCode.storageError,
          notes: [AisetBootstrapNote.lkgNotConsulted],
          reads: 1,
          stored: bootDescriptorInvalid),
      Cell('absent + seed → seeded through the atomic conditional create',
          _docApi(null),
          outcome: AisetBootstrapOutcome.seeded,
          read: AisetStorageOutcome.absent,
          reads: 2,
          creates: 1,
          stored: bootSeed,
          seed: bootSeed),
      Cell('absent + no seed → startedEmpty; the store saw the GET only',
          _docApi(null),
          outcome: AisetBootstrapOutcome.startedEmpty,
          read: AisetStorageOutcome.absent,
          reads: 1,
          notes: [AisetBootstrapNote.emptyNotStored]),
      Cell('unparsable text → invalid: the profile DOES name the corruption',
          _docApi(bootUnparsable),
          outcome: AisetBootstrapOutcome.failed,
          read: AisetStorageOutcome.invalid,
          code: AisetErrorCode.storageError,
          notes: [AisetBootstrapNote.lkgNotConsulted],
          reads: 1,
          stored: bootUnparsable),
      Cell('undecodable bytes → unavailable; the store still serves them',
          _docApiRaw(const [0xFF, 0xFE, 0x41]),
          outcome: AisetBootstrapOutcome.failed,
          read: AisetStorageOutcome.unavailable,
          code: AisetErrorCode.storageError,
          reads: 1,
          bytes: 'fffe41'),
      Cell('403 → forbidden and zero creates', _docApi(null, forbidden: true),
          outcome: AisetBootstrapOutcome.failed,
          read: AisetStorageOutcome.forbidden,
          code: AisetErrorCode.forbidden,
          reads: 1),
      Cell('transport down → unavailable and zero creates',
          _docApi(null, down: true),
          outcome: AisetBootstrapOutcome.failed,
          read: AisetStorageOutcome.unavailable,
          code: AisetErrorCode.storageError,
          reads: 1),
    ]);
  });

  // --------------------------------------------------- the A45 honest path --
  group('A45: a create the source cannot express is told, never emulated', () {
    test('the aiset_service profile refuses createIfAbsent at the port with '
        'UNSUPPORTED_CAPABILITY and names the out-of-band route', () async {
      final transport = AisetFakeTransport();
      FakeSmartServer().wire(transport); // the document is ABSENT
      final profile = AisetRemoteServiceStorage(AisetRemoteConfig(
          transport: transport, base: '/api/settings', documentId: 'd'));
      await expectLater(
          profile.createIfAbsent(bootSeed),
          throwsA(isA<AisetFailure>()
              .having((f) => f.code, 'code', AisetErrorCode.unsupportedCapability)
              .having((f) => f.message, 'message', contains('out of band'))));
    });

    test('the bootstrap never even reaches that refusal: the absence reads '
        'as unavailable and NOTHING beyond the one load is sent', () async {
      final env = _service()();
      final result = await env.run(seed: bootSeed);
      expect(result.outcome, AisetBootstrapOutcome.failed);
      expect(result.readOutcome, AisetStorageOutcome.unavailable);
      expect(env.calls.creates, 0,
          reason: 'an answer that cannot tell absence from corruption seeds nothing');
      expect(env.calls.cas, 0, reason: 'and no blind write substitutes for it');
      expect(env.requests, 1, reason: 'exactly the probe read reached the backend');
      expect(env.stored(), isNull, reason: 'the backend state is untouched');
    });

    test('the host refusal path keeps the guidance in the RESULT and asks '
        'exactly once', () async {
      final env = _host()();
      final result = await env.run(seed: bootSeed);
      expect(result.outcome, AisetBootstrapOutcome.firstRunBlocked);
      expect(result.readOutcome, AisetStorageOutcome.absent,
          reason: 'the absence WAS confirmed here — that is what separates this '
              'cell from the service profile above');
      expect(result.summary, contains('out of band'));
      expect(result.summary, contains('create-if-absent is atomic'),
          reason: 'the host is told the alternative: a source whose create is expressible');
      expect(result.session, isNull);
      expect(result.isUsable, isFalse);
      expect(env.calls.creates, 1, reason: 'asked once, refused, not asked again');
      expect(env.calls.cas, 0, reason: 'NO blind CAS substitutes for the refused create');
      expect(env.stored(), isNull);
    });

    test('where the create IS expressible, two racing first launches '
        'converge on one document instead of overwriting each other', () async {
      final dir = tempDir();
      final a = _ioIn(dir, null)();
      final b = _ioIn(dir, null)();
      final results = await Future.wait(
          [a.run(seed: bootSeed), b.run(seed: bootSeedOther)]);
      final landed = File('$dir/cfg.json5').readAsStringSync();
      expect([bootSeed, bootSeedOther], contains(landed),
          reason: 'amendment 11: exactly one create survived');
      for (final result in results) {
        expect(result.outcome, AisetBootstrapOutcome.seeded);
        expect(result.revision, sourceRevisionOfBytes(storedBytesOf(dir)),
            reason: 'both runs end on the ONE stored document');
      }
      expect(
          results.where((r) => r.notes.contains(AisetBootstrapNote.createConverged)),
          hasLength(1),
          reason: 'exactly one run converged on the other\'s create');
    });
  });

  // ------------------------------------------- unavailable is never absent --
  group('unavailable NEVER seeds, on every adapter that can hit it (STO-05)',
      () {
    test('each adapter\'s own failure answer leaves zero writes behind',
        () async {
      final cases = <String, EnvBuilder>{
        'native_file (undecodable bytes)': _ioRaw(const [0xFF, 0xFE]),
        'web_local_storage (blocked storage)':
            _ls(_envelope(bootValid), available: false),
        'web_indexed_db (no store)': _idb(<String, String>{}, available: false),
        'host_api (failure answer)': _host(readFailure: 'backend down', held: bootValid),
        'aiset_service (transport down)': _service(down: true),
        'document_api (transport down)': _docApi(null, down: true),
      };
      expect(cases.length, 6, reason: 'every non-memory adapter is covered');
      for (final entry in cases.entries) {
        final env = entry.value();
        final result = await env.run(seed: bootSeed);
        expect(result.outcome, AisetBootstrapOutcome.failed, reason: entry.key);
        expect(result.readOutcome, AisetStorageOutcome.unavailable, reason: entry.key);
        expect(env.calls.reads, 1, reason: '${entry.key}: exactly one probe read');
        expect(env.calls.creates, 0,
            reason: '${entry.key}: a failed read never authorizes a seed');
        expect(env.calls.cas, 0, reason: '${entry.key}: and never a blind write');
        expect(result.failure?.code, AisetErrorCode.storageError, reason: entry.key);
        expect(result.isUsable, isFalse, reason: entry.key);
      }
    });

    test('the LYING host — it reports failure while its place really holds a '
        'document — is still not an absence, and its bytes survive', () async {
      // The `aiset_storage_host` contract says a host that CANNOT TELL
      // answers a failure and never an absence. The worst case that rule
      // exists for is a host that reports failure while holding a real
      // document: a bootstrap that read "failure" as "absent" would seed over
      // it. The bridge forwards the answer honestly; the bootstrap acts on the
      // class and never on the host's private truth.
      final host = LyingHost(bootValid, hostToken);
      final env = Env(() => AisetBootstrapSourceHostApi(AisetHostBridgeStorage(host)),
          () => host.text);
      final result = await env.run(seed: bootSeed);
      expect(result.outcome, AisetBootstrapOutcome.failed);
      expect(result.readOutcome, AisetStorageOutcome.unavailable);
      expect(env.calls.reads, 1);
      expect(env.calls.creates, 0, reason: 'unavailable ≠ absent: zero creates');
      expect(env.calls.cas, 0);
      expect(host.text, bootValid,
          reason: 'the document the host lied about is intact');
    });

    test('forbidden is likewise never absence, on every adapter that can '
        'refuse', () async {
      final cases = <String, EnvBuilder>{
        'host_api': _host(forbidden: 'denied', held: bootValid),
        'aiset_service': _service(forbidden: true),
        'document_api': _docApi(null, forbidden: true),
      };
      for (final entry in cases.entries) {
        final env = entry.value();
        final result = await env.run(seed: bootSeed);
        expect(result.outcome, AisetBootstrapOutcome.failed, reason: entry.key);
        expect(result.readOutcome, AisetStorageOutcome.forbidden, reason: entry.key);
        expect(result.failure?.code, AisetErrorCode.forbidden, reason: entry.key);
        expect(env.calls.creates, 0, reason: '${entry.key}: a refusal seeds nothing');
        expect(env.calls.cas, 0, reason: entry.key);
      }
    });
  });

  // ------------------------------------------- LKG only where declared --
  group('the LKG seam is consulted only where the adapter declares it', () {
    test('native file: a REAL backup chain recovers, the recovery is '
        'distinct from loaded, and the invalid source is not overwritten',
        () async {
      // The unit suite scripts both halves; what it cannot show is that the
      // adapter's declared `loadLkg: true` corresponds to a backup that
      // actually loads. So the chain here is real: create, one conditional
      // write to fill level 1, then break the current file.
      final dir = tempDir();
      final store = AisetNativeFileStorage('$dir/cfg.json5');
      await store.createIfAbsent(bootSeed);
      final first = await store.read();
      await store.compareAndSwap(
          expectedRevision: first.revision, sourceText: '{ volume: 2, voice: "backup" }');
      File('$dir/cfg.json5').writeAsStringSync(bootDescriptorInvalid);
      expect(store.capabilities.loadLkg, isTrue);

      var seamCalls = 0;
      final result = await AisetBootstrap(
        source: AisetBootstrapSourceLocal(store),
        documentId: 'cfg',
        principal: Principal.demo(),
        descriptorSource: bootDescriptor,
        lastKnownGood: () async {
          seamCalls++;
          return store.loadLkg();
        },
      ).run();
      expect(result.outcome, AisetBootstrapOutcome.recoveredFromLkg);
      expect(result.outcome, isNot(AisetBootstrapOutcome.loaded),
          reason: 'LKG-01: a fallback is REPORTED, not folded into a plain load');
      expect(result.readOutcome, AisetStorageOutcome.presentInvalid,
          reason: 'the class of the original read stays visible');
      expect(seamCalls, 1,
          reason: 'load and loadLkg are separate calls and the load side is '
              'never retried');
      expect(result.isUsable, isFalse,
          reason: 'no session opens over a source that is still broken');
      expect(result.snapshot!.loadedFrom, 'lkg');
      expect(result.notes, contains(AisetBootstrapNote.lkgFallbackReported));
      expect(File('$dir/cfg.json5').readAsStringSync(), bootDescriptorInvalid,
          reason: 'amendment 11: a fallback MUST NOT overwrite an invalid '
              'current source');
    });

    test('an adapter that promises no loadLkg NEVER sees the seam, even when '
        'the app wired one', () async {
      final undeclared = <String, EnvBuilder>{
        'memory': _memory(bootDescriptorInvalid),
        'web_local_storage': _ls(_envelope(bootDescriptorInvalid)),
        'web_indexed_db': _idb(_idbEnvelope(bootDescriptorInvalid)),
        'host_api': _host(present: bootDescriptorInvalid),
        'document_api': _docApi(bootDescriptorInvalid),
      };
      for (final entry in undeclared.entries) {
        final env = entry.value();
        expect(env.storage.capabilities.loadLkg, isFalse, reason: entry.key);
        var seamCalls = 0;
        final result = await env.run(
            lastKnownGood: () async {
              seamCalls++;
              return const AisetStoredDocument(
                  sourceText: bootValid, revision: 'sha256:seam');
            });
        expect(result.outcome, AisetBootstrapOutcome.failed, reason: entry.key);
        expect(result.readOutcome, AisetStorageOutcome.presentInvalid, reason: entry.key);
        expect(seamCalls, 0,
            reason: '${entry.key}: consulting a seam the adapter never promised '
                'is the emulated capability amendment 11 forbids');
        expect(result.notes, contains(AisetBootstrapNote.lkgNotConsulted),
            reason: entry.key);
        expect(result.failure?.code, AisetErrorCode.storageError, reason: entry.key);
        expect(env.calls.cas, 0, reason: entry.key);
      }
    });

    test('the aiset_service profile DOES declare loadLkg, so its '
        'descriptor-invalid source recovers through the app seam', () async {
      final env = _service(present: bootDescriptorInvalid)();
      var seamCalls = 0;
      final result = await env.run(
          lastKnownGood: () async {
            seamCalls++;
            return const AisetStoredDocument(
                sourceText: bootValid, revision: 'sha256:lkg', loadedFrom: 'lkg');
          });
      expect(env.storage.capabilities.loadLkg, isTrue,
          reason: 'the /load/lkg route exists on the baseline (amendment 10)');
      expect(result.outcome, AisetBootstrapOutcome.recoveredFromLkg);
      expect(seamCalls, 1);
      expect(result.revision, 'sha256:lkg',
          reason: 'the reported revision is the fallback\'s own token; the seam '
              'answer is the ONLY document the host is shown');
      expect(env.calls.cas, 0);
    });
  });

  // ------------------------------------------------------ revision --
  group('the revision the bootstrap reports is the store\'s own token', () {
    test('native file: sha256 over the bytes actually on disk', () async {
      final env = _io(bootValid)();
      final result = await env.run();
      final bytes = File('${env.dir}/cfg.json5').readAsBytesSync();
      expect(result.revision, sourceRevisionOfBytes(bytes));
      expect(result.revision, sourceRevisionOfText(bootValid));
    });

    test('memory and document_api: the digest of the stored text / bytes',
        () async {
      expect((await _memory(bootValid)().run()).revision,
          sourceRevisionOfText(bootValid));
      final docApi = _docApi(bootValid)();
      final served = (await docApi.run()).revision;
      expect(served, sourceRevisionOfBytes(utf8.encode(bootValid)),
          reason: 'the profile\'s revision IS the ETag over the bytes it served');
    });

    test('the Web fakes: an ENVELOPE-INTERNAL token, and the guarantee is '
        'that the envelope is self-consistent', () async {
      // Both Web adapters keep source and revision in ONE container
      // (`SPEC.md` amendment 10), so what the port promises is not "the token
      // is the hash of the container" but "the token inside the container is
      // the hash of the text inside it". That is the claim pinned here; the
      // in-tree precedents are the same envelope-identity check in
      // `cas_across_adapters_test.dart` and `bootstrap_test.dart`'s
      // `HostShapedStorage` (a token is the adapter's own business).
      for (final entry in <String, EnvBuilder>{
        'web_local_storage': _ls(_envelope(bootValid)),
        'web_indexed_db': _idb(_idbEnvelope(bootValid)),
      }.entries) {
        final env = entry.value();
        final result = await env.run();
        final envelope = jsonDecode(env.rawContainer()!) as Map<String, Object?>;
        expect(envelope['v'], 1, reason: entry.key);
        expect(envelope['text'], bootValid, reason: entry.key);
        expect(envelope['rev'], sourceRevisionOfText(envelope['text']! as String),
            reason: '${entry.key}: a rebuilt container around different bytes is '
                'corruption, not a re-hash');
        expect(result.revision, envelope['rev'],
            reason: '${entry.key}: the bootstrap reports the envelope token, '
                'never a locally computed guess');
      }
    });

    test('host_api: the host token verbatim — the bridge invents no digest',
        () async {
      final env = _host(present: bootValid)();
      final result = await env.run();
      expect(result.revision, hostToken);
      expect(result.revision, isNot(startsWith('sha256:')));
      expect(result.session!.snapshot.sourceRevision, hostToken);
    });

    test('a seeded run reports the store\'s token for the seed; a startedEmpty '
        'run reports NONE, because nothing is stored to CAS against', () async {
      final seeded = _io(null)();
      final seedResult = await seeded.run(seed: bootSeed);
      expect(seedResult.revision,
          sourceRevisionOfBytes(File('${seeded.dir}/cfg.json5').readAsBytesSync()));
      final empty = _io(null)();
      final emptyResult = await empty.run();
      expect(emptyResult.revision, isNull);
      expect(emptyResult.snapshot!.loadedFrom, 'empty');
      expect(emptyResult.snapshot!.sourceRevision, isEmpty);
      expect(File('${empty.dir}/cfg.json5').existsSync(), isFalse);
    });
  });
}

// ---------------------------------------------------------------------------
// The harness: one cell = a fresh backend + the documented outcome + the
// exact port call counts + the bytes left behind.
// ---------------------------------------------------------------------------

/// Builds one fresh backend for one cell.
typedef EnvBuilder = Env Function();

/// What one cell asserts. `stored` is the source text the backend holds after
/// the run (`null`, the default: it holds nothing); a cell whose bytes the
/// test cannot read back (an unreadable file) sets `hasStored: false` and
/// lets the call counts carry the claim.
class Cell {
  /// One matrix row.
  const Cell(this.label, this.builder,
      {required this.outcome,
      required this.read,
      required this.reads,
      this.creates = 0,
      this.code,
      this.notes = const [],
      this.stored,
      this.container,
      this.bytes,
      this.hasStored = true,
      this.seed});

  /// The human-readable cell name.
  final String label;

  /// The backend factory.
  final EnvBuilder builder;

  /// The documented run outcome.
  final AisetBootstrapOutcome outcome;

  /// The documented probe-read class.
  final AisetStorageOutcome? read;

  /// The exact number of `AisetStorage.read` calls.
  final int reads;

  /// The exact number of `AisetStorage.createIfAbsent` calls.
  final int creates;

  /// The stable failure code, when the class has one.
  final String? code;

  /// The exact note list.
  final List<String> notes;

  /// The source text the backend holds afterwards.
  final String? stored;

  /// The raw container the backend holds afterwards (an untouched broken
  /// envelope), asserted instead of [stored] when given.
  final String? container;

  /// The hex of the raw BYTES the backend holds afterwards, asserted instead
  /// of [stored] when given — for cells whose bytes are not text.
  final String? bytes;

  /// Whether [stored] is asserted at all.
  final bool hasStored;

  /// The seed text the run offers.
  final String? seed;
}

/// Runs one adapter's cells as tests.
void runMatrix(String adapter, List<Cell> cells) {
  for (final cell in cells) {
    test(cell.label, () async {
      final env = cell.builder();
      final result = await env.run(seed: cell.seed);
      final where = '$adapter / ${cell.label}';
      expect(result.outcome, cell.outcome, reason: where);
      expect(result.readOutcome, cell.read, reason: where);
      expect(result.failure?.code, cell.code, reason: where);
      expect(result.notes, cell.notes, reason: where);
      expect(env.calls.reads, cell.reads, reason: '$where (read calls)');
      expect(env.calls.creates, cell.creates, reason: '$where (create calls)');
      expect(env.calls.cas, 0,
          reason: '$where: NO bootstrap class writes over what it just read '
              '(SPEC.md amendment 11, STO-05)');
      if (cell.creates == 1) {
        expect(env.calls.createTexts, [cell.seed],
            reason: '$where: the seed travelled verbatim, exactly once');
      }
      if (cell.container != null) {
        expect(env.rawContainer(), cell.container,
            reason: '$where (the raw container stands untouched)');
      } else if (cell.bytes != null) {
        expect(hexOf(env.rawBytes()!), cell.bytes,
            reason: '$where (the stored bytes stand untouched)');
      } else if (cell.hasStored) {
        expect(env.stored(), cell.stored, reason: '$where (state)');
      }
      expect(
          result.isUsable,
          const {
            AisetBootstrapOutcome.loaded,
            AisetBootstrapOutcome.seeded,
            AisetBootstrapOutcome.startedEmpty,
          }.contains(cell.outcome),
          reason: '$where: a usable session exactly for the three completed classes');
      expect(result.mode, env.source.mode, reason: where);
      expect(result.documentId, 'cfg', reason: where);
      // The summary is stable vocabulary plus the document id — never a path,
      // an endpoint or a value (amendments 26 and 36).
      expect(result.summary, contains('cfg'), reason: where);
      if (env.dir.isNotEmpty) {
        expect(result.summary, isNot(contains(env.dir)),
            reason: '$where: the summary leaks the filesystem path');
      }
    });
  }
}

/// The port call counters.
class Calls {
  /// How many times each port member ran.
  int reads = 0, creates = 0, cas = 0;

  /// The source text each create was handed.
  final List<String> createTexts = [];
}

/// One live cell: a freshly built adapter behind the recorder, plus the ways
/// to observe what it holds afterwards.
class Env {
  /// Builds the cell around [makeSource]; the adapter it delivers is put
  /// behind a [Recorder] so the call counts are the port's own.
  Env(this._makeSource, this._readBack,
      {String? Function()? rawContainer, List<int>? Function()? rawBytes, String? dir})
      : calls = Calls(),
        dir = dir ?? '',
        _container = rawContainer,
        _bytes = rawBytes {
    final built = _makeSource();
    final recorder = Recorder(calls, built.storage);
    _source = switch (built) {
      AisetBootstrapSourceMemory() => AisetBootstrapSourceMemory(recorder),
      AisetBootstrapSourceLocal() => AisetBootstrapSourceLocal(recorder),
      AisetBootstrapSourceHostApi() => AisetBootstrapSourceHostApi(recorder),
      AisetBootstrapSourceRemoteApi(:final profile) =>
        AisetBootstrapSourceRemoteApi(recorder, profile: profile),
    };
  }

  /// The counters of this cell's run.
  final Calls calls;

  /// The temp directory of an io cell, when it has one.
  final String dir;

  final AisetBootstrapSource Function() _makeSource;
  late final AisetBootstrapSource _source;
  final String? Function() _readBack;
  final String? Function()? _container;
  final List<int>? Function()? _bytes;
  int Function()? _requests;

  /// The source the run uses (recorder in front of the adapter).
  AisetBootstrapSource get source => _source;

  /// The delivered adapter, recorder included.
  AisetStorage get storage => _source.storage;

  /// What the backend holds now as source text, `null` for nothing.
  String? stored() => _readBack();

  /// The raw container behind it (the Web envelopes); falls back to [stored]
  /// for backends with no container.
  String? rawContainer() => _container?.call() ?? _readBack();

  /// The raw bytes behind the cell's document: the io file or the
  /// `document_api` store's served body.
  List<int>? rawBytes() => _bytes?.call();

  /// The requests the remote fakes received (`0` with no request log).
  int get requests => _requests?.call() ?? 0;

  /// Set by the remote builders to expose their request log.
  set requestsCounter(int Function() counter) => _requests = counter;

  /// Runs the bootstrap over this cell.
  Future<AisetBootstrapResult> run(
      {String? seed, AisetLastKnownGoodLoader? lastKnownGood}) {
    return AisetBootstrap(
      source: _source,
      documentId: 'cfg',
      principal: Principal.demo(),
      descriptorSource: bootDescriptor,
      seedText: seed,
      lastKnownGood: lastKnownGood,
    ).run();
  }
}

/// The port recorder: counts calls, forwards everything verbatim.
class Recorder implements AisetStorage {
  /// Wraps [inner].
  Recorder(this.calls, this.inner);

  /// The counters this recorder fills.
  final Calls calls;

  /// The wrapped adapter.
  final AisetStorage inner;

  @override
  AisetStorageCapabilities get capabilities => inner.capabilities;

  @override
  Future<AisetStoredDocument> read() {
    calls.reads++;
    return inner.read();
  }

  @override
  Future<AisetCommitResult> compareAndSwap(
      {required String expectedRevision, required String sourceText}) {
    calls.cas++;
    return inner.compareAndSwap(expectedRevision: expectedRevision, sourceText: sourceText);
  }

  @override
  Future<AisetCommitResult> createIfAbsent(String sourceText) {
    calls.creates++;
    calls.createTexts.add(sourceText);
    return inner.createIfAbsent(sourceText);
  }
}

/// A temp directory removed with the running test's teardown.
String tempDir() {
  final dir = Directory.systemTemp.createTempSync('bootmatrix');
  addTearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });
  return dir.path;
}

/// The raw bytes of the io cell's document file.
List<int> storedBytesOf(String dir) => File('$dir/cfg.json5').readAsBytesSync();

EnvBuilder _memory(String? text) => () {
      final store = AisetMemoryStorage(initialText: text ?? '', absent: text == null);
      return Env(() => AisetBootstrapSourceMemory(store), () => store.text);
    };

EnvBuilder _io(String? text) => () => _ioIn(tempDir(), text)();

EnvBuilder _ioIn(String dir, String? text) => () {
      final file = File('$dir/cfg.json5');
      if (text != null) file.writeAsStringSync(text);
      final store = AisetNativeFileStorage(file.path);
      return Env(() => AisetBootstrapSourceLocal(store),
          () => file.existsSync() ? file.readAsStringSync() : null,
          dir: dir);
    };

EnvBuilder _ioRaw(List<int> bytes) => () {
      final dir = tempDir();
      final file = File('$dir/cfg.json5')..writeAsBytesSync(bytes);
      final store = AisetNativeFileStorage(file.path);
      // The cell's readBack mirrors the ADAPTER's view: undecodable
      // bytes are reported as "no readable document", which is what
      // makes the outcome class the load-bearing assertion.
      return Env(() => AisetBootstrapSourceLocal(store), () => null,
          rawBytes: () => file.readAsBytesSync(), dir: dir);
    };

EnvBuilder _ioIsDirectory() => () {
      final dir = tempDir();
      Directory('$dir/cfg.json5').createSync();
      final store = AisetNativeFileStorage('$dir/cfg.json5');
      return Env(() => AisetBootstrapSourceLocal(store), () => null, dir: dir);
    };

EnvBuilder _ioUnreadable() => () {
      // Running as `dev` with no sudo: chmod 000 is the portable way to make
      // a real file unreadable.
      final dir = tempDir();
      final file = File('$dir/cfg.json5')..writeAsStringSync(bootValid);
      Process.runSync('chmod', ['000', file.path]);
      addTearDown(() => Process.runSync('chmod', ['644', file.path]));
      final store = AisetNativeFileStorage(file.path);
      return Env(() => AisetBootstrapSourceLocal(store), () => null, dir: dir);
    };

EnvBuilder _ls(Map<String, String> state, {bool available = true, int? quota}) => () {
      final store = AisetWebLocalStorageStorage.withBackend(
          backend: FakeLocalStorageBackend(
              state: state, available: available, quota: quota ?? 5 * 1024 * 1024),
          storageKey: lsKey);
      return Env(() => AisetBootstrapSourceLocal(store), () => _envelopeText(state[lsKey]),
          rawContainer: () => state[lsKey]);
    };

EnvBuilder _lsRaw(String value) => () {
      final state = <String, String>{lsKey: value};
      final store = AisetWebLocalStorageStorage.withBackend(
          backend: FakeLocalStorageBackend(state: state), storageKey: lsKey);
      return Env(() => AisetBootstrapSourceLocal(store), () => _envelopeText(state[lsKey]),
          rawContainer: () => state[lsKey]);
    };

EnvBuilder _idb(Map<String, String> state, {bool available = true, bool failGet = false}) =>
    () {
      final db = FakeIndexedDbDatabase()..state.addAll(state);
      if (failGet) {
        db.failNextGet = const AisetWebStoreException(AisetWebStoreProblem.unavailable,
            detail: 'the store refuses the request');
      }
      final store = AisetWebIndexedDbStorage.withBackend(
          backend: FakeIndexedDbBackend(database: db, available: available),
          documentKey: idbKey);
      return Env(() => AisetBootstrapSourceLocal(store),
          () => _envelopeText(db.state[idbKey]),
          rawContainer: () => db.state[idbKey]);
    };

EnvBuilder _idbRaw(String value) => () {
      final db = FakeIndexedDbDatabase()..state[idbKey] = value;
      final store = AisetWebIndexedDbStorage.withBackend(
          backend: FakeIndexedDbBackend(database: db), documentKey: idbKey);
      return Env(() => AisetBootstrapSourceLocal(store),
          () => _envelopeText(db.state[idbKey]),
          rawContainer: () => db.state[idbKey]);
    };

EnvBuilder _host(
        {String? present,
        String? held,
        String token = hostToken,
        bool capableCreate = false,
        String? readFailure,
        String? invalid,
        String? forbidden,
        String? throwCode,
        bool throwRaw = false}) =>
    () {
      final host = _ScriptHost(
          present: present,
          held: held ?? present,
          token: token,
          capableCreate: capableCreate,
          readFailure: readFailure,
          invalid: invalid,
          forbidden: forbidden,
          throwCode: throwCode,
          throwRaw: throwRaw);
      final store = AisetHostBridgeStorage(host);
      return Env(() => AisetBootstrapSourceHostApi(store), () => host.text);
    };

EnvBuilder _service(
        {String? present,
        bool down = false,
        bool forbidden = false,
        bool corrupt = false}) =>
    () {
      final server = FakeSmartServer(text: present);
      if (corrupt) server.setCorrupt(bootUnparsable);
      final transport = AisetFakeTransport();
      server.wire(transport);
      final loadRoute = '${server.base}/load';
      if (down) {
        transport.route('POST', loadRoute, (_) => RemoteResponse.failed('connection-failed'));
      }
      if (forbidden) {
        transport.route(
            'POST',
            loadRoute,
            (_) => RemoteResponse.http(403,
                bodyText: '{"ok":false,"error":{"code":"FORBIDDEN","message":"denied"}}'));
      }
      final store = AisetRemoteServiceStorage(AisetRemoteConfig(
          transport: transport, base: server.base, documentId: server.documentId));
      final env = Env(() => AisetBootstrapSourceRemoteApi(store,
          profile: AisetRemoteProfile.aisetService), () => server.text);
      env.requestsCounter = () => server.requests.length;
      return env;
    };

EnvBuilder _docApi(String? text, {bool forbidden = false, bool down = false}) => () {
      final server = FakeDocumentServer(text: text);
      final transport = AisetFakeTransport();
      server.wire(transport);
      if (forbidden) {
        server.intercept = (request) => request.method == 'GET'
            ? RemoteResponse.http(
                403, bodyText: '{"ok":false,"error":{"code":"FORBIDDEN","message":"no"}}')
            : null;
      }
      if (down) {
        server.intercept = (request) => RemoteResponse.failed('connection-refused');
      }
      final store = AisetRemoteDocumentApiStorage(AisetRemoteConfig(
          transport: transport, base: server.base, documentId: server.documentId));
      final env = Env(() => AisetBootstrapSourceRemoteApi(store,
          profile: AisetRemoteProfile.documentApi), () => server.text);
      env.requestsCounter = () => server.requests.length;
      return env;
    };

EnvBuilder _docApiRaw(List<int> bytes) => () {
      final server = FakeDocumentServer(text: bootValid)..bytes = bytes;
      final transport = AisetFakeTransport();
      server.wire(transport);
      final store = AisetRemoteDocumentApiStorage(AisetRemoteConfig(
          transport: transport, base: server.base, documentId: server.documentId));
      final env = Env(() => AisetBootstrapSourceRemoteApi(store,
          profile: AisetRemoteProfile.documentApi), () => server.text,
          rawBytes: () => server.bytes);
      env.requestsCounter = () => server.requests.length;
      return env;
    };

/// A host that reports failure while its place really holds a document.
class LyingHost extends Object with AisetHostOptionalCreate implements AisetHostStorage {
  /// Holds [text] under [token] and always answers a read failure.
  LyingHost(this.text, this.token);

  /// The bytes the host place holds.
  String text;

  /// The host's token for [text].
  String token;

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
      note: 'a host that reports failure while holding a document');

  @override
  Future<AisetHostReadResult> read() async =>
      const AisetHostReadFailure(reason: 'the host cannot tell');

  @override
  Future<AisetHostCommitOutcome> compareAndSwap(
          {required String expectedRevision, required String sourceText}) async =>
      const AisetHostCommitRejected();
}

/// A host whose read answer is exactly what the cell says.
class _ScriptHost extends Object with AisetHostOptionalCreate
    implements AisetHostStorage {
  _ScriptHost(
      {this.present,
      this.held,
      required this.token,
      this.capableCreate = false,
      this.readFailure,
      this.invalid,
      this.forbidden,
      this.throwCode,
      this.throwRaw = false});

  /// The document the read answer claims, `null` for any
  /// non-present answer.
  String? present;

  /// What the host place REALLY holds — independent of the read
  /// answer, so a cell can say "it holds a document and reports failure".
  final String? held;

  /// The observable state, i.e. [held] unless a create landed.
  String? get text => _created ?? held;
  String? _created;
  String token;
  final bool capableCreate;
  final String? readFailure;
  final String? invalid;
  final String? forbidden;
  final String? throwCode;
  final bool throwRaw;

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
      note: 'scripted probe host');

  @override
  Future<AisetHostReadResult> read() async {
    if (throwRaw) throw StateError('the host blew up outside its contract');
    final code = throwCode;
    if (code != null) throw AisetFailure(code, 'the host threw on read');
    final failed = readFailure;
    if (failed != null) return AisetHostReadFailure(reason: failed);
    final bad = invalid;
    if (bad != null) return AisetHostReadInvalid(reason: bad);
    final denied = forbidden;
    if (denied != null) return AisetHostReadForbidden(reason: denied);
    final held = present;
    if (held == null) return const AisetHostReadAbsent();
    return AisetHostReadPresent(text: held, revision: token);
  }

  @override
  Future<AisetHostCommitOutcome> compareAndSwap(
          {required String expectedRevision, required String sourceText}) async =>
      const AisetHostCommitRejected();

  @override
  Future<AisetHostCreateOutcome> createIfAbsent(String sourceText) async {
    if (!capableCreate) return super.createIfAbsent(sourceText);
    _created = sourceText;
    present = sourceText;
    token = 'host-created-1';
    return const AisetHostCreateCommitted(revision: 'host-created-1');
  }
}

/// The localStorage cell's one-key envelope.
Map<String, String> _envelope(String text) => {
      lsKey: jsonEncode({'v': 1, 'text': text, 'rev': sourceRevisionOfText(text)}),
    };

/// The IndexedDB cell's envelope, under the store's document key.
Map<String, String> _idbEnvelope(String text) => {
      idbKey: jsonEncode({'v': 1, 'text': text, 'rev': sourceRevisionOfText(text)}),
    };

/// The text an envelope carries; `null` for anything the adapter would not
/// accept as a document (absent key, corrupt or incomplete container).
String? _envelopeText(String? container) {
  if (container == null) return null;
  try {
    final envelope = jsonDecode(container);
    if (envelope is Map && envelope['text'] is String) return envelope['text']! as String;
  } on FormatException {
    return null;
  }
  return null;
}

/// The lowercase hex of [bytes], for a cell that asserts raw bytes.
String hexOf(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

