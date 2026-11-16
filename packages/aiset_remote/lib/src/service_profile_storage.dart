/// The `remote_api` / `aiset_service` profile: the Flutter side of
/// the Python `aiset` backend's operation API
/// (`SPEC.md` amendment 10, route contract per the executed
/// baseline at `d4adb45`).
///
/// Every baseline fact below was confirmed BOTH by reading the
/// routes and by executing the service and the real HTTP
/// dispatcher in-process (probe outputs are
/// recorded in the slice report); `file:line` citations are
/// to the reference `aiset-python` clone @
/// `d4adb45cff867811e69c7439f22a9df93b0d01a9`.
///
/// ## The routes this adapter uses
///
/// * `POST {base}/load` (`httpd.py:291-294`) →
///   `{ok:true, document, loaded, revision,
///   descriptor_revision, origin, invalid_on_disk, effective,
///   provenance, reason?}` (`service.py:163-189
///   LoadResult.to_dict`; executed shape). It RE-READS the
///   disk (`service.py:1112-1148`) and is the only
///   route that refreshes the server's state cache, so the
///   CAS re-check runs on it. It carries NO
///   source text: `effective` is decoded data, and a
///   corrupt document reports the DUMMY empty
///   state (`service.py:1232-1249`) — which is why
///   [read] refuses any `invalid_on_disk` answer
///   instead of ever handing `{}` back as a document
///   (handing it back would make a corrupt file look like an
///   empty valid one, and the next save would
///   bulldoze it: amendment 11's four-way
///   separation, STO-05).
/// * `GET {base}/value?document=&path=&view=source`
///   (`httpd.py:202-208`) → `{ok:true, …, revision,
///   descriptor_revision, exists, value_text, format, field,
///   invalid_on_disk, …}` (executed). At the root
///   pointer `value_text` is the ROOT SLICE:
///   `Document.value_text` → `source_of` →
///   `text[node.start : node.end]` (`jsonsrc.py:572-588`,
///   `service.py:501-513`), the stored text with the
///   outer leading/trailing trivia excluded
///   (executed: a file ending in `\n` answers
///   WITHOUT that newline). That is exactly the text the
///   server's batch runs on: `state.text` is the
///   same stored text (`service.py:842`), every
///   `apply_*` returns the full text with the
///   addressed splice replaced (`jsonsrc.py:616-742`) and the
///   server re-hashes the full written bytes itself
///   (`store.py:127-128`) — so this adapter never has to
///   reconstruct outer trivia, and every diff it plans is
///   slice-vs-slice on texts of the same class.
/// * `POST {base}/operations` (`httpd.py:271-282`) →
///   the atomic batch: `{ok:true, document,
///   valid, dry_run, operations, issues, revision,
///   descriptor_revision, stored?, application?,
///   changed_paths?, commit_report?}`
///   (`service.py:757-835` + `service.py:1595-1629`; executed:
///   success carries `stored:true` + new `revision` +
///   `commit_report`; stale expected revision → 409
///   `REVISION_CONFLICT` with `detail: current=… client=…`;
///   missing pair → 428 `REVISION_REQUIRED`; a
///   descriptor-undeclared pointer → 422 `VALIDATION_ERROR`
///   whose issues name the path with rule `operation`, and
///   the file bytes stay UNCHANGED
///   (all-or-nothing, `service.py:768-770` docstring +
///   `:791-798`, executed).
/// * `GET {base}/descriptor?document=` (`httpd.py:196-201`) →
///   `{ok:true, valid, document, descriptor, revision}`
///   (`service.py:664-679`; executed): `revision` is the
///   `expected_descriptor_revision` the write routes demand.
/// * `POST {base}/load/lkg` (`httpd.py:296-299`) → the explicit
///   last-known-good load (`service.py:461-465`, `:1151-1164`),
///   permission `settings_load_lkg` (`service.py:462`), 404
///   `NO_VALID_BACKUP` when nothing valid is there
///   (`service.py:1153-1159`, executed shape).
///
/// ## The create-if-absent FINDING (A45 candidate)
///
/// The baseline HTTP API CANNOT create a document, and no
/// client-side emulation is honest:
///
/// * a document comes to exist through `Service.register` at a
///   host-chosen FILE path, and registering NEVER
///   writes the file (executed: `register` then
///   `os.path.exists` → `False`);
/// * there is NO create route in the dispatcher's whole route
///   table (`httpd.py:196-320`);
/// * every read AND write route loads the state first
///   (`service.py:773` for operations, `:614` for set,
///   `:1105-1110` generally); executed: `POST /load`,
///   `POST /operations` (with a well-formed
///   `None`/`None` pair) and `POST /value` on a
///   REGISTERED-BUT-ABSENT document all answered `500
///   {"ok":false,"error":{"code":"STORAGE_ERROR","message":
///   "Document 'absent' does not exist"}}` and created NOTHING
///   (`store.py:193-197` raises `StorageError` for the missing
///   file);
/// * `expected_revision: null` does NOT mean "expect
///   absent" — it means "the pair is missing" and answers
///   `REVISION_REQUIRED` 428 (`service.py:1326-1330`
///   `if not source_revision or not descriptor_revision`).
///   Executed on a PRESENT document: `None`/`None`,
///   `""`/`""`, and each half alone, ALL answer
///   `REVISION_REQUIRED`; there is NO "null = must
///   be absent" versus "no check" distinction anywhere in
///   the API. So even the tempting
///   "create batch with expected=null" is not a
///   conditional create — the server refuses it
///   before looking at the document, and a
///   client that "emulated" create by loading
///   first and blind-writing on failure would face the
///   final fact:
/// * a CLIENT cannot distinguish "absent" from
///   "present but unreadable": an absent FILE answers 500
///   `STORAGE_ERROR` (`store.py:195`), an
///   UNREGISTERED id answers 404 `NOT_FOUND`
///   (`service.py:374-377`; executed), and a present-but-invalid
///   file answers 200 with `invalid_on_disk:true`
///   and the dummy state (`service.py:1232-1249`). A
///   "load failed → seed" rule would therefore seed over a
///   document that is merely unreadable, and
///   seeding over a file whose bytes the server will
///   not interpret is the exact `SPEC.md` amendment 11
///   violation (STO-05: "a read error never
///   authorizes overwriting a document").
///
/// [createIfAbsent] is therefore an honest
/// `UNSUPPORTED_CAPABILITY` refusal on this profile (amendments
/// 11 and 38; the localStorage capability refusal in
/// `aiset_storage_web` is the in-tree precedent). The
/// pre-check load still runs first, because the
/// provably-existing cases DO get the port's
/// `alreadyExists` answer with the existing revision
/// (a converged second launch must not even see the
/// refusal). Consequence for the bootstrap of
/// slice 2E-c2: a remote `aiset_service`
/// document must be seeded OUT OF BAND (the operator
/// registers and creates the file), or the
/// `document_api` profile must be used, where
/// create-if-absent is expressible atomically
/// (`If-None-Match: *`).
///
/// ## Outcomes, exactly
///
/// * [compareAndSwap] re-checks the CURRENT state with a fresh
///   `POST /load` (the route that re-reads the disk —
///   executed: after a foreign on-disk write, `/load`
///   reports the NEW revision while the cached state still
///   answers per the old one), plans the candidate as an
///   operation batch (`operations_planner.dart`), and sends
///   `POST /operations` with `expected_revision` + a freshly
///   fetched `expected_descriptor_revision`. The
///   server's own pair check (`service.py:1326-1341`) plus
///   under-lock disk re-compare (`service.py:802-807`, `store.py:151-172`
///   sidecar `flock`) is the authoritative CAS.
/// * `ok:true` + `stored:true` →
///   [AisetCommitStatus.committed] with the server's new
///   revision and the parsed `commit_report`,
///   after a single post-commit VERIFICATION re-read
///   of the root slice: if the stored bytes do not equal the
///   candidate, the outcome is downgraded to
///   UNCERTAIN with an audit event (`server_text_diverged`) —
///   a committed flag the client cannot stand behind is
///   worse than an honest re-read (`SPEC.md` amendment
///   8: on uncertainty the state is re-read).
/// * Envelope errors → [AisetCommitStatus.rejected] or
///   [AisetCommitStatus.revisionConflict] WITH THE STABLE CODE
///   PRESERVED in the detail (`SPEC.md` amendment 26), except the
///   codes that straddle the commit — `STORAGE_ERROR`
///   (the failed-replace report `store.py:343-348` +
///   `service.py:810-813`), `INTERNAL_ERROR` (the dispatcher's
///   blanket 500, `httpd.py:153-162`, reached by
///   the post-commit apply/notify/audit tail at
///   `service.py:816-835` — the write DID land there)
///   and `CALLBACK_TIMEOUT` (same tail) — which map to
///   [AisetCommitStatus.uncertain]. `LOCK_TIMEOUT` maps to
///   REJECTED with the code preserved: the executed
///   baseline takes the sidecar flock strictly BEFORE its
///   critical section (`store.py:151-169`), so that answer
///   provably never entered the write — unlike a bare 5xx
///   without an envelope, which stays uncertain.
/// * An unreached answer (timeout, connection failure,
///   cancellation) after the command POST →
///   [AisetCommitStatus.uncertain], never rejected: "after an
///   indeterminate outcome the state is checked instead of a
///   blind retry" (`SPEC.md` amendments 8 and 10). REREADING
///   IS THE PIPELINE'S JOB — this adapter never re-sends a
///   command it already POSTed, and a timeout BEFORE the
///   POST (the re-check reads) is a thrown
///   `STORAGE_ERROR` with provably nothing written.
///
/// ## The server's stale-cache edge (baseline defect
/// candidate for the notes file)
///
/// `_check_revisions` compares the client's pair
/// against the SERVER's CACHED state (`service.py:1326-1341`);
/// that cache refreshes only on an explicit
/// load (`service.py:1105-1110` — `reread_interval_seconds`
/// defaults to `0.0`, `store.py:32`, nothing polls the disk).
/// Executed: with a foreign write ALREADY on disk,
/// `/operations` carrying the server's cached revision is judged
/// against the cache. This adapter always pairs its own
/// fresh `POST /load` with the command, so on-disk drift the
/// cached check would wave through is caught client-side; and
/// the worst remaining case (drift between THIS client's
/// load and its POST) is answered by the under-lock disk
/// re-compare as `REVISION_CONFLICT`/`STORAGE_ERROR` — a
/// refusal, never an overwrite.
library;

import 'package:aiset_core/aiset_core.dart';

import 'config.dart';
import 'envelope_codec.dart';
import 'operations_planner.dart';
import 'text_util.dart';

/// The `aiset_service` profile of `SPEC.md` amendment 10,
/// implementing the [AisetStorage] port over the Python backend's
/// operation API. See the library doc for the executed-route
/// facts, the create-if-absent finding and the exact
/// outcome mapping.
final class AisetRemoteServiceStorage implements AisetStorage {
  /// Binds the profile to one registered document behind
  /// [config]. [onAudit] receives values-free adapter events
  /// (`cas_revision_conflict`, `cas_unsupported`,
  /// `command_uncertain`, `command_unreached`,
  /// `server_text_diverged`, `create_refused`, …) the way the
  /// local adapters' sinks do.
  AisetRemoteServiceStorage(this.config, {this.onAudit});

  /// The profile configuration (transport seam, base path,
  /// document id, timeout, limits, headers).
  final AisetRemoteConfig config;

  /// The adapter's audit sink; payloads name routes, revisions and
  /// stable codes, never document content (`SPEC.md`
  /// amendment 26).
  final void Function(String name, Map<String, Object?> payload)? onAudit;

  late final RemoteCaller _caller = RemoteCaller(config);

  @override
  AisetStorageCapabilities get capabilities => _capabilities;

  static const AisetStorageCapabilities _capabilities = AisetStorageCapabilities(
    mode: StorageMode.remoteApi,
    // The backend's store is a real file on the server
    // (`store.py`); durability is the server's promise,
    // declared here because amendment 11 requires the
    // truth about the MODE, not about this client's cache.
    persistent: true,
    // CAS is what the write routes execute: the revision-pair
    // check (`service.py:1326-1341`) and the under-lock
    // re-compare against the disk bytes (`service.py:802-807`)
    // refuse a stale writer, and the replace is atomic
    // (`store.py:303-348`). Executed: a stale
    // expected revision answered 409 + `REVISION_CONFLICT` and
    // the file stayed unchanged.
    conditionalWrite: true,
    // EVERY write through this backend serializes on the
    // server's sidecar `flock` taken before the
    // compare+replace (`store.py:151-172` `_FileLock`,
    // `service.py:802` `with state.registration.store.lock():`),
    // so several client contexts (isolates, tabs, devices)
    // hitting ONE backend process race honestly — the
    // capability-honesty clause of the task: the flag speaks of
    // the SERVER's lock, and the note names the
    // boundary (a deployment that shards one document id
    // across processes WITHOUT a shared store file
    // voids it, and such a deployment must not
    // advertise this profile's cross-context promise).
    crossContextConcurrency: true,
    // The server edits the stored SOURCE text with
    // localized, byte-preserving operations (`jsonsrc.py`
    // `apply_*` over the lossless CST; `store.py:130-136`
    // decode/encode with no newline translation) —
    // that IS what `apply_set`/`apply_add`/… do, and
    // this adapter never round-trips the text through a decoder.
    sourcePreservation: true,
    // A `.back` chain EXISTS on the server
    // (`store.py:222-245`) but NO route lists or reads
    // individual slots; the only backup surface the baseline
    // exposes over HTTP is the LKG load, declared below.
    // Amendment 11: "a missing capability MUST NOT be
    // imitated by an empty successful result" — no chain
    // access, so no `backup` promise.
    backup: false,
    // No history route exists (full route table
    // `httpd.py:196-320`).
    history: false,
    // `POST /load/lkg` exists (`httpd.py:296-299`,
    // `service.py:461-465`) and answers 404 `NO_VALID_BACKUP`
    // when nothing valid is there (`service.py:1153-1159`,
    // executed).
    loadLkg: true,
    // The baseline serves no event stream / SSE / long-poll
    // route (route table `httpd.py:196-320`); external edits are
    // adopted by an explicit reread, as in the local adapters.
    changeNotifications: false,
    // The backend compiles the descriptor and runs
    // the full validation in the write path, re-validating
    // under the lock (`service.py:757-835`, `:812`, `:1072-1088`);
    // per amendment 10 its acceptance is AUTHORITATIVE —
    // which is the capabilities' DEFAULT
    // (`ValidationAuthority.descriptor`), stated here
    // rather than passed redundantly.
    note: 'aiset_service: conditional writes are serialized by the '
        'SERVER-side lock. There is NO create route over this '
        'API, so createIfAbsent refuses honestly (class doc: the '
        'create-if-absent FINDING). A backend that does not share '
        'one store file across its writers voids the cross-context '
        'promise.',
  );

  // -- the port ----------------------------------------------------------

  @override
  Future<AisetStoredDocument> read() async {
    // Two round trips BY DESIGN. `POST /load` is the
    // only route that RE-READS the disk and refreshes the
    // server's state (`service.py:1112-1148`); `GET /value`
    // carries the root source slice, which `/load`
    // does not (class doc). `loadedFrom`: 'remote'
    // for the ordinary file state; 'lkg' when
    // the SERVER adopted a backup because the current file
    // is invalid (`service.py:1127-1141`,
    // `loaded: "lkg"`, executed shape).
    final load = _caller.readOrThrow(
        await _caller.ask('POST', '/load', jsonBody: {'document': config.documentId}),
        'state');
    final revision = load['revision'];
    if (revision is! String || revision.isEmpty) {
      throw AisetFailure(
        AisetErrorCode.storageError,
        'The remote load answered without a revision',
      );
    }
    if (load['invalid_on_disk'] == true) {
      // EXISTS BUT UNREADABLE AS A DOCUMENT, with no
      // backup the server could have adopted (the
      // executed fallback shape answers
      // `loaded:"lkg"` + `invalid_on_disk:false` INSTEAD —
      // service.py:1127-1141, probe-confirmed): never
      // absence (amendment 11, STO-05), and never the
      // server's dummy `{}` either. The bootstrap's LKG
      // path ([loadLkg]) is the way forward. The revision is disclosed in the detail:
      // a client CANNOT compute it from anything
      // (the bytes are not readable), and the
      // baseline's own conflict details carry revisions
      // (`service.py:1331-1334`), so naming it is
      // contract-consistent and values-free.
      throw AisetFailure(
        AisetErrorCode.storageError,
        'The stored document is invalid on the server; an invalid document '
            'is not an absent one, and its text is not readable',
        detail: 'revision=$revision reason=${load['reason'] ?? ''}',
      );
    }
    final value = _caller.readOrThrow(
        await _caller.ask('GET', '/value',
            query: {'document': config.documentId, 'path': '', 'view': 'source'}),
        'document root slice');
    if (value['exists'] == false) {
      // For the ROOT pointer this is a contract
      // violation rather than a state: `find('')`
      // returns the root node for every PARSED
      // document (`service.py:498-500` answers
      // exists:false only for CHILD pointers absent from the
      // document), and the executed INVALID state's
      // dummy `Document("{}")` answers `exists:true` with
      // the DUMMY `'{}'` value_text and the CORRUPT
      // revision (probe-confirmed). That dummy never reaches
      // this line: the /load `invalid_on_disk`
      // branch above throws first — which is the
      // entire point of ordering /load before /value.
      throw AisetFailure(
        AisetErrorCode.storageError,
        'The server does not answer a source slice for the document root; a '
            'concurrent invalid write or a server fault state — not absence',
        detail: 'revision=$revision',
      );
    }
    final text = value['value_text'];
    if (text is! String) {
      throw AisetFailure(
        AisetErrorCode.storageError,
        'The remote value answer carried no source text',
      );
    }
    // The pair this document RETURNED must be consistent
    // (port rule: revision is "the revision the adapter
    // computed for THOSE bytes"). /value carries the revision of
    // the state its text came FROM (executed
    // GetResult: `revision` + `value_text` from one
    // `_state` read; the root revision token is
    // `revision_of_bytes` of the stored file —
    // store.py:127-128). A concurrent /load by
    // another client between OUR two calls could
    // refresh the cache in between, so prefer the value's
    // own token when both are present, and audit
    // the drift rather than hide it.
    final valueRevision = value['revision'];
    var pairRevision = revision;
    if (valueRevision is String && valueRevision.isNotEmpty) {
      if (valueRevision != revision) {
        _audit('read_pair_refreshed', {'load': revision, 'value': valueRevision});
      }
      pairRevision = valueRevision;
    }
    return AisetStoredDocument(
      sourceText: text,
      revision: pairRevision,
      loadedFrom: load['loaded'] == 'lkg' ? 'lkg' : 'remote',
      metadata: const {
        'storage': 'aiset_service',
        // The class doc's root-slice rule: the text
        // excludes the document's OUTER trivia; no
        // route reads those bytes, and none is
        // claimed (DECISION(remote-outer-trivia)).
        'textIsRootSlice': true,
      },
    );
  }

  @override
  Future<AisetCommitResult> compareAndSwap({
    required String expectedRevision,
    required String sourceText,
  }) async {
    // The port's precondition, same as the local adapters: a
    // blank expectation is refused before any byte leaves this
    // isolate (DECISION(port-contract),
    // `aiset_storage_io/lib/src/native_file_storage.dart:234-244`).
    if (expectedRevision.trim().isEmpty) {
      return const AisetCommitResult(
        AisetCommitStatus.rejected,
        detail: 'a conditional write requires the expected revision',
      );
    }
    if (hasUnpairedSurrogate(sourceText)) {
      return const AisetCommitResult(
        AisetCommitStatus.rejected,
        detail: 'the candidate contains an unpaired surrogate; the baseline '
            'JSON encoder would not round-trip it '
            '(DECISION(unpaired-surrogates), same reading as '
            'aiset_storage_web)',
      );
    }
    if (utf8Length(sourceText) > config.limits.maxFileSize) {
      return AisetCommitResult(
        AisetCommitStatus.rejected,
        detail: 'the candidate exceeds the ${config.limits.maxFileSize}-byte '
            'limit; nothing was sent',
      );
    }
    // -- re-check: a fresh read. Every failure here is a
    // thrown storage error with the write never started
    // (class doc, "Outcomes, exactly"); a timeout on THIS
    // read is a READ failure, not an uncertain write.
    final current = await read();
    if (current.revision != expectedRevision) {
      _audit('cas_revision_conflict', {
        'client': expectedRevision,
        'stored': current.revision,
      });
      return AisetCommitResult(
        AisetCommitStatus.revisionConflict,
        revision: current.revision,
        detail: 'the server holds ${current.revision}; the batch was not sent',
      );
    }
    // -- plan the batch against the text the re-check just read.
    final plan = planOperations(beforeText: current.sourceText, afterText: sourceText);
    switch (plan) {
      case OperationsBatch(:final operations) when operations.isEmpty:
        // The candidate addresses byte-equal text: the
        // expectation already holds, nothing to
        // write. (The baseline refuses an empty batch,
        // `service.py:775-777`, verified, so this
        // branch must NOT send one.)
        return AisetCommitResult(AisetCommitStatus.committed, revision: current.revision);
      case OperationsBatch(:final operations):
        return _sendBatch(operations, current.revision, sourceText);
      case OperationsUnsupported(:final reason):
        _audit('cas_unsupported', {'reason': reason});
        return AisetCommitResult(
          AisetCommitStatus.rejected,
          revision: current.revision,
          detail: 'UNSUPPORTED_CAPABILITY: $reason; nothing was sent',
        );
    }
  }

  Future<AisetCommitResult> _sendBatch(
    List<Map<String, Object?>> operations,
    String expectedRevision,
    String candidateText,
  ) async {
    // The descriptor revision the write routes demand, fetched
    // FRESH so a descriptor swap between the client's read and
    // this command is answered by the server's own
    // `REVISION_CONFLICT` (`service.py:1336-1341`, executed)
    // rather than smuggled past it.
    final descriptor = _caller.readOrThrow(
        await _caller.ask('GET', '/descriptor', query: {'document': config.documentId}),
        'descriptor');
    final descriptorRevision = descriptor['revision'];
    if (descriptorRevision is! String || descriptorRevision.isEmpty) {
      throw AisetFailure(
        AisetErrorCode.storageError,
        'The remote descriptor answer carried no revision',
      );
    }
    var answer = await _postOperations(operations, expectedRevision, descriptorRevision);
    // The remove/drop fallback, ONE re-issue (never a
    // loop). Executed: a `remove` on an UNDECLARED key
    // answers 422 `VALIDATION_ERROR` whose issues name the
    // refused pointer with rule `operation`
    // (`service.py:878-886` + `:987-988`); `drop` is the
    // operation for exactly those keys (`service.py:859-863`
    // comment: "remove cannot do this because it resolves the
    // node first and answers NotFound for exactly the keys we
    // want gone"). A refused batch wrote NOTHING
    // (all-or-nothing, `service.py:768-798`, executed), so
    // re-issuing the SAME batch with the named key planned as
    // `drop` cannot damage the current state, and the re-issue
    // carries the SAME expected revision pair — a
    // concurrent writer that landed in between is still answered
    // `REVISION_CONFLICT`.
    final undeclared = _undeclaredDeletionPath(answer);
    if (undeclared != null) {
      // The planner never emits `drop` itself, so a fallback
      // batch containing one proves the flip found its
      // target; an unrelated NOT_FOUND issue path
      // (e.g. a pointer the batch never named)
      // must not re-send the identical batch.
      final flips = operations
          .where((op) => op['op'] == 'remove' && op['path'] == undeclared)
          .length;
      if (flips > 0) {
        final fallback = [
          for (final op in operations)
            if (op['op'] == 'remove' && op['path'] == undeclared)
              {...op, 'op': 'drop'}
            else
              op,
        ];
        answer = await _postOperations(fallback, expectedRevision, descriptorRevision);
      }
    }
    return _commitOutcome(answer, candidateText);
  }

  Future<RemoteAnswer> _postOperations(
    List<Map<String, Object?>> operations,
    String expectedRevision,
    String descriptorRevision,
  ) {
    return _caller.ask('POST', '/operations', jsonBody: {
      'document': config.documentId,
      'operations': operations,
      'expected_revision': expectedRevision,
      'expected_descriptor_revision': descriptorRevision,
    });
  }

  /// Maps a command-phase answer to the port outcome (class doc,
  /// "Outcomes, exactly"). The success extraction lives
  /// here because it knows the baseline's
  /// `OperationsResult` fields.
  Future<AisetCommitResult> _commitOutcome(
    RemoteAnswer answer,
    String candidateText,
  ) async {
    switch (answer) {
      case RemoteAnswerOk(:final data):
        if (data['stored'] != true) {
          // Executed baseline: a non-dry run
          // answers `stored: true` together with the
          // application/commit fields, or raises. An
          // ok answer without the flag is outside
          // the contract, and because the command DID reach
          // the server, the honest reading of
          // "committed-but-unconfirmed" is UNCERTAIN — the
          // caller re-reads; this adapter never repeats the
          // command.
          _audit('command_malformed', {'reason': 'ok-without-stored'});
          return const AisetCommitResult(
            AisetCommitStatus.uncertain,
            detail: 'the batch command answered ok without a stored '
                'flag; re-read the state, do not repeat the write',
          );
        }
        final revision = data['revision'];
        final committed = AisetCommitResult(
          AisetCommitStatus.committed,
          revision: revision is String && revision.isNotEmpty ? revision : null,
          report: _reportFrom(data['commit_report']),
        );
        return _verifyCommitted(committed, revision, candidateText);
      case RemoteAnswerError(:final failure, :final httpStatus, :final unknownCode):
        if (unknownCode == null && failure.code == AisetErrorCode.revisionConflict) {
          // Amendment 26: the STABLE CODE is preserved in
          // the detail. The conflict's own
          // `detail` names the current revision
          // (`service.py:1331-1334`, executed shape
          // `current=sha256:… client=…`), so the caller re-reads
          // WITH the token the server already disclosed (a
          // fresh read would reveal the same thing; the server
          // just saved the round trip).
          return AisetCommitResult(
            AisetCommitStatus.revisionConflict,
            revision: _currentRevisionFromDetail(failure.detail),
            detail: 'remote code REVISION_CONFLICT (HTTP $httpStatus): '
                '${failure.message}${failure.detail == null ? '' : ' [${failure.detail}]'}',
          );
        }
        final code = unknownCode ?? failure.code;
        if (unknownCode == null && kRemoteUncertainWriteCodes.contains(code)) {
          // The code itself names the straddling class
          // (class doc: STORAGE_ERROR / INTERNAL_ERROR /
          // CALLBACK_TIMEOUT). LOCK_TIMEOUT is DELIBERATELY not
          // in the set: the executed baseline answers it
          // strictly before the critical section
          // (`store.py:151-169`), so it is a provable refusal.
          _audit('command_uncertain', {'code': code, 'status': httpStatus});
          return AisetCommitResult(
            AisetCommitStatus.uncertain,
            detail: 'the write command is not provably unwritten: the server '
                'answered $code (HTTP $httpStatus); re-read the state, do not '
                'repeat the write',
          );
        }
        if (unknownCode != null && httpStatus >= 500) {
          // A namespaced code we cannot interpret at a
          // server-state status: uncertain is the safe reading.
          _audit('command_uncertain', {'code': code, 'status': httpStatus});
          return AisetCommitResult(
            AisetCommitStatus.uncertain,
            detail: 'the write command answered unknown code $code at HTTP '
                '$httpStatus; re-read the state, do not repeat the write',
          );
        }
        return AisetCommitResult(
          AisetCommitStatus.rejected,
          detail: 'remote code $code (HTTP $httpStatus): ${failure.message} '
              '[server CAS refused; the stable code is preserved]',
        );
      case RemoteAnswerMalformed(:final unreached, :final reason, :final status):
        if (unreached) {
          // Timeout / connection loss after the POST left the
          // building: the amendment 8/10 indeterminate class.
          // NEVER rejected, never retried here.
          _audit('command_unreached', {'reason': reason});
          return AisetCommitResult(
            AisetCommitStatus.uncertain,
            detail: 'the batch command did not verifiably complete ($reason); '
                're-read the state, do not repeat the write',
          );
        }
        if (status == null || status >= 500 || status < 400) {
          // A 2xx whose verdict cannot be read, a 5xx
          // (a proxy in front of a landed write is
          // indistinguishable from a refusal), or an
          // answer with no status at all: every one of
          // these could hide a COMMITTED batch.
          // The honest class is UNCERTAIN — a 200 the
          // codec could not parse is precisely "the command
          // may have landed and answered weirdly".
          _audit('command_uncertain', {'reason': reason, 'status': status});
          return AisetCommitResult(
            AisetCommitStatus.uncertain,
            detail: 'the write command answered unparseably at HTTP '
                '${status ?? '<none>'} ($reason); re-read the state, do not '
                'repeat the write',
          );
        }
        // A reached 4xx without a readable envelope: a
        // refusal (the server's own success path always
        // answers inside the contract, `service.py:1595-1629`).
        return AisetCommitResult(
          AisetCommitStatus.rejected,
          detail: 'the write command answered outside the envelope '
              'contract ($reason at HTTP $status)',
        );
    }
  }

  /// Post-commit verification. The port's promise is that a
  /// [AisetCommitStatus.committed] means THESE bytes
  /// are stored; the server's batch can also land text
  /// that merely passed validation — the
  /// baseline's array re-render normalizes separators
  /// (`jsonsrc.py:709-725` `apply_move`, `:756`
  /// `_append_item` re-render the container
  /// body), so "the operations applied" is not
  /// byte-identity with the candidate. This reads the
  /// root slice back ONCE and downgrades a
  /// disagreement to UNCERTAIN with an audit event, so the
  /// pipeline re-reads instead of believing wrong
  /// text was stored (`SPEC.md` amendment 8:
  /// uncertainty forces a re-read, never a repeated write).
  Future<AisetCommitResult> _verifyCommitted(
    AisetCommitResult committed,
    Object? serverRevision,
    String candidateText,
  ) async {
    final RemoteAnswer answer;
    try {
      answer = await _caller.ask('GET', '/value',
          query: {'document': config.documentId, 'path': '', 'view': 'source'});
    } on Object catch (error) {
      // The verify READ itself failed (a throwing host
      // transport is a host bug, but a BUG IS STILL AN UNCONFIRMED
      // COMMIT): uncertain, never a blind re-POST of the
      // batch.
      _audit('verify_unreached', {'reason': error.runtimeType.toString()});
      return AisetCommitResult(
        AisetCommitStatus.uncertain,
        revision: serverRevision is String ? serverRevision : committed.revision,
        detail: 'the commit could not be verified by a re-read; re-read '
            'the state, do not repeat the write',
      );
    }
    switch (answer) {
      case RemoteAnswerOk(:final data):
        final text = data['value_text'];
        if (data['exists'] == true && text is String && text == candidateText) {
          return committed;
        }
        if (data['exists'] == true && text is String) {
          _audit('server_text_diverged', {'stored': data['revision']});
          return AisetCommitResult(
            AisetCommitStatus.uncertain,
            revision: data['revision'] is String ? data['revision'] as String : null,
            detail: 'the batch committed, but the server\'s stored root slice '
                'diverges from the candidate; re-read and rebuild, do not '
                'repeat the write',
          );
        }
        _audit('verify_diverged', {});
        return AisetCommitResult(
          AisetCommitStatus.uncertain,
          detail: 'the post-commit read did not confirm the candidate '
              'text; re-read the state, do not repeat the write',
        );
      case RemoteAnswerError():
        _audit('verify_diverged', {'code': answer.failure.code});
        return AisetCommitResult(
          AisetCommitStatus.uncertain,
          detail: 'the post-commit read was refused (${answer.failure.code}); '
              're-read the state, do not repeat the write',
        );
      case RemoteAnswerMalformed():
        _audit('verify_diverged', {'reason': answer.reason});
        return AisetCommitResult(
          AisetCommitStatus.uncertain,
          detail: 'the post-commit read did not answer inside the '
              'envelope contract (${answer.reason}); re-read the state, do '
              'not repeat the write',
        );
    }
  }

  @override
  Future<AisetCommitResult> createIfAbsent(String sourceText) async {
    // The finding, in code — see the library doc, "The
    // create-if-absent FINDING". The pre-check load runs first
    // because the honest answers differ:
    final answer =
        await _caller.ask('POST', '/load', jsonBody: {'document': config.documentId});
    switch (answer) {
      case RemoteAnswerOk(:final data):
        final revision = data['revision'];
        if (revision is String && revision.isNotEmpty) {
          // A document IS stored (valid, or
          // present-but-invalid — `invalid_on_disk` with the
          // dummy state still carries the revision of the
          // EXISTING bytes). The create converges on it
          // exactly as the port demands.
          return AisetCommitResult(
            AisetCommitStatus.alreadyExists,
            revision: revision,
            detail: 'the aiset_service backend already stores this document; a '
                'create never overwrites it'
                '${data['invalid_on_disk'] == true ? ' (the stored document is '
                    'invalid on disk — resolve that state first; it is not '
                    'absence)' : ''}',
          );
        }
        // An ok load without a revision is outside the
        // contract; the create cannot be answered from a broken
        // envelope.
        throw AisetFailure(
          AisetErrorCode.storageError,
          'The create pre-check answered ok without a revision',
        );
      case RemoteAnswerError(:final failure, :final unknownCode):
        if (unknownCode == null && failure.code == AisetErrorCode.storageError) {
          // THE data-loss footgun the baseline hands to any
          // client that reads this as absence: the SAME
          // answer covers "file absent" and "file
          // unreadable" (`store.py:191-197`), and no
          // operation could make the create conditional on
          // absence anyway (no route creates; the write routes
          // refuse without a revision pair — all
          // executed). Reporting `alreadyExists`
          // would be a lie; reporting created would be the
          // overwrite STO-05 forbids. The honest
          // answer is the capability refusal, with the blocking
          // fact named.
          _audit('create_refused', {'reason': 'no create route; storage-error pre-check'});
          throw AisetFailure(
            AisetErrorCode.unsupportedCapability,
            'The aiset_service backend cannot create documents over HTTP: no '
                'route writes an absent document, expected_revision=null means '
                '"revision pair missing" (REVISION_REQUIRED), and an absent '
                'document answers the same STORAGE_ERROR an unreadable one '
                'does, so create-if-absent cannot be expressed safely. Seed '
                'the document out of band (Service.register + '
                'the operator-created file) or use the document_api profile, '
                'where the create is expressible with If-None-Match: *',
            detail: failure.message,
          );
        }
        // An unregistered document id (NOT_FOUND 404), a
        // permission refusal, or any other
        // named server verdict: a real failure,
        // propagated with its stable code.
        throw failure;
      case RemoteAnswerMalformed(:final unreached, :final reason):
        if (unreached) {
          throw AisetFailure(
            AisetErrorCode.storageError,
            'The remote backend could not be reached for the create pre-check; '
                'an unreachable store is never an absent document (STO-05)',
            detail: reason,
          );
        }
        throw AisetFailure(
          AisetErrorCode.storageError,
          'The create pre-check answered outside the envelope contract',
          detail: reason,
        );
    }
  }

  // -- the profile's server-side extras (NOT port members; the io
  // adapter's AisetBackupChain is the in-tree precedent) ---------------

  /// The explicit last-known-good load:
  /// `POST {base}/load/lkg` (`httpd.py:296-299`), the baseline's
  /// newest-valid-backup walk on the SERVER
  /// (`service.py:1151-1164`), permission `settings_load_lkg`
  /// (`service.py:462`), and 404 `NO_VALID_BACKUP` when the
  /// chain holds nothing valid (`service.py:1153-1159`).
  /// `load` and `loadLkg` are SEPARATE calls
  /// (`SPEC.md` amendment 11); like the baseline's own
  /// `load_lkg` (`service.py:461-465`), this method only
  /// RETURNS the LKG document — adopting it is the
  /// caller's command, and a failure of the current file
  /// never overwrites it (the route is read-only on
  /// the current bytes, `service.py:1151-1164`).
  Future<AisetStoredDocument> loadLkg() async {
    final load = _caller.readOrThrow(
        await _caller.ask('POST', '/load/lkg', jsonBody: {'document': config.documentId}),
        'last-known-good state');
    final revision = load['revision'];
    if (revision is! String || revision.isEmpty) {
      throw AisetFailure(
        AisetErrorCode.storageError,
        'The remote LKG load answered without a revision',
      );
    }
    // Executed baseline fact: `load_lkg` ADOPTS the LKG as the
    // server's CURRENT state (`service.py:463` →
    // `_load_state(force_lkg=True)` stores the built state;
    // `service.py:1162`), so the root slice read right
    // AFTER this load is the LKG text. If a concurrent writer
    // lands between the two calls, the value answer carries a
    // different revision than the one this load reported — the
    // PAIR returned here is value.revision + value text,
    // internally consistent with whatever state the
    // second call observed. The caller that must not race
    // re-reads after adoption, exactly as the amendment
    // prescribes.
    final value = _caller.readOrThrow(
        await _caller.ask('GET', '/value',
            query: {'document': config.documentId, 'path': '', 'view': 'source'}),
        'LKG document root slice');
    final text = value['value_text'];
    final valueRevision = value['revision'];
    if (text is! String || valueRevision is! String || valueRevision.isEmpty) {
      throw AisetFailure(
        AisetErrorCode.storageError,
        'The remote LKG value answer carried no source text and revision',
      );
    }
    return AisetStoredDocument(
      sourceText: text,
      revision: valueRevision,
      loadedFrom: 'lkg',
      metadata: const {'storage': 'aiset_service', 'textIsRootSlice': true},
    );
  }

  /// The SERVER's current descriptor revision
  /// (`GET {base}/descriptor`, `httpd.py:196-201`) — what the
  /// write routes demand as `expected_descriptor_revision`;
  /// the bootstrap of slice 2E-c2 can handshake on it (the
  /// baseline has NO capability-advertisement route —
  /// verified against the full route table — so amendment
  /// 22's "explicit configuration and compatibility tests" are
  /// the only handshake, and this call is one of
  /// them).
  Future<String> serverDescriptorRevision() async {
    final descriptor = _caller.readOrThrow(
        await _caller.ask('GET', '/descriptor', query: {'document': config.documentId}),
        'descriptor');
    final revision = descriptor['revision'];
    if (revision is! String || revision.isEmpty) {
      throw AisetFailure(
        AisetErrorCode.storageError,
        'The remote descriptor answer carried no revision',
      );
    }
    return revision;
  }

  // -- internals -----------------------------------------------------------

  /// The refused batch's undeclared-deletion path, if it is the
  /// one the remove/drop fallback may re-issue: a
  /// `VALIDATION_ERROR` whose issues name a path with the
  /// `operation` rule (the executed shape: `Operation 1 (remove)
  /// failed: Path '/x' is not declared by the descriptor`,
  /// `service.py:878-886`). `null` for every other refusal.
  String? _undeclaredDeletionPath(RemoteAnswer answer) {
    if (answer case RemoteAnswerError(:final failure, :final unknownCode)
        when unknownCode == null && failure.code == AisetErrorCode.validationError) {
      for (final issue in failure.issues) {
        if (issue.rule == 'operation' && issue.path.isNotEmpty) {
          return issue.path;
        }
      }
    }
    return null;
  }

  /// The `current=sha256:…` token a baseline conflict detail
  /// carries (`service.py:1331-1334`, executed), when present.
  String? _currentRevisionFromDetail(String? detail) {
    if (detail == null) return null;
    return RegExp(r'current=(sha256:[0-9a-f]{32})').firstMatch(detail)?.group(1);
  }

  CommitReport? _reportFrom(Object? raw) {
    if (raw is! Map) return null;
    final report = raw.cast<String, Object?>();
    return CommitReport(
      committed: report['committed'] == true,
      revision: report['revision'] is String ? report['revision'] as String : null,
      uncertain: report['uncertain'] == true,
      detail: report['detail'] is String ? report['detail'] as String : '',
      document: report['document'] is String ? report['document'] as String : config.documentId,
    );
  }

  void _audit(String name, Map<String, Object?> payload) =>
      onAudit?.call(name, {'document': config.documentId, ...payload});
}
