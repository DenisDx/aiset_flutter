/// The `remote_api` / `document_api` profile: the dumb-storage
/// contract of `SPEC.md` amendment 10.
///
/// Amendment 10: in this profile "the backend provides source
/// JSON5, a revision and a CONDITIONAL SAVE of the full candidate,
/// while the library builds and validates the candidate locally".
/// Amendment 22: this profile "uses the contract of amendment 10
/// and is not presented as full `aiset_service`" — validation,
/// operation batching and merges all happen CLIENT-side through
/// `aiset_core`; the server only ever stores whole byte sequences.
///
/// DECISION(profile-wire): THE WIRE SHAPE OF THIS PROFILE IS OUR
/// DESIGN. The Python baseline has no dumb-storage HTTP counterpart
/// (its only served API is the smart `aiset_service` dispatcher,
/// `httpd.py:196-320`, verified route-by-route), so amendment 22's
/// "connect to Python through its EXISTING endpoints" binds the
/// OTHER profile only. This class defines the minimal REST shape
/// amendment 10's semantics demand, using only standard HTTP
/// conditionals (RFC 9110 §8.8.3 `ETag`, §8.14.2 `If-Match`,
/// §8.14.3 `If-None-Match`):
///
/// * `GET  {base}/document` → `200` + the raw source bytes +
///   `ETag: "<revision>"`; a clean `404` is ABSENCE
///   (the dumb store can distinguish absent from unreadable,
///   which the smart server's file store cannot — see the
///   `service_profile_storage.dart` class doc);
/// * `PUT  {base}/document` + `If-Match: "<revision>"` + the
///   candidate's exact bytes → `2xx`/`201` + `ETag` of the
///   stored bytes on success; `412` when the stored revision
///   no longer matches (the server evaluated the condition
///   ATOMICALLY — standard HTTP, not an invented handshake, so
///   amendment 22's "a mandatory handshake absent from the Python
///   implementation MUST NOT be invented" is not
///   engaged: `If-Match` is HTTP itself, not an aiset protocol);
///   `404` when the resource is absent (no non-empty `If-Match`
///   matches "no stored revision", the established port reading
///   DECISION(port-contract-cas-absent));
/// * `PUT  {base}/document` + `If-None-Match: *` + the initial
///   bytes → `201` + `ETag` when the document was absent (the
///   existence check and the write are ONE atomic conditional at
///   the server); `412` when something exists, nothing written;
/// * a transport failure (timeout, connection loss,
///   cancellation) is `STORAGE_ERROR` for a GET and UNCERTAIN for
///   a PUT — an unreachable server is never an absent document
///   (`SPEC.md` amendment 11, STO-05) and a timed-out conditional
///   save is never a refusal (amendment 8).
///
/// The revision token is the core's `sha256:` source revision of
/// the stored BYTES (BOM included), [sourceRevisionOfBytes] — the
/// same token the local adapters compute, so a revision means one
/// thing across the product. A `200` GET's bytes are checked
/// against its `ETag` header and a mismatch is a storage
/// failure (a proxy that rewrote the body is not data), so this
/// profile requires a transport that surfaces response bytes
/// ([RemoteResponse.bodyBytes]); the `dart:io` leaf and the shipped
/// fake provide them, and a host transport that cannot leaves the
/// field `null` — the adapter then reports `STORAGE_ERROR` rather than
/// hash a possibly-BOM-stripped string (amendment 3: the stored
/// bytes ARE the document).
///
/// Capability honesty: [AisetStorageCapabilities.backup],
/// [AisetStorageCapabilities.history] and
/// [AisetStorageCapabilities.loadLkg] are FALSE because THIS WIRE
/// SHAPE has no such routes yet — amendment 11: "A remote or host
/// backend without backup gets no LKG promise from a local
/// non-authoritative cache". [advertisedCapabilities] is the
/// explicit, reviewed seam for a future version to accept a
/// server's capability advertisement WITHOUT changing this contract.
library;

import 'dart:convert';

import 'package:aiset_core/aiset_core.dart';

import 'config.dart';
import 'envelope_codec.dart';
import 'remote_transport.dart';
import 'text_util.dart';

/// The `document_api` profile of `SPEC.md` amendment 10,
/// implementing the [AisetStorage] port over the minimal
/// conditional-write document store described above.
/// Validation and operation batching are the CLIENT's job in
/// this profile — that is what `AisetService`
/// (aiset_core) provides; the adapter is the byte
/// store.
final class AisetRemoteDocumentApiStorage implements AisetStorage {
  /// Binds the profile to one document behind [config]. The
  /// document id is sent to the server as a `document`
  /// query parameter (the same route serves many documents); a
  /// server that hosts ONE document per path ignores it.
  /// [onAudit] receives values-free adapter events.
  ///
  /// [advertisedCapabilities] is the RESERVED capability seam
  /// (see the field doc): a host that has VERIFIED
  /// (out of band, per `SPEC.md` amendment 22's
  /// "explicit configuration" rule — there is no
  /// baseline advertisement to read) that its server offers more
  /// than this wire version's static truth passes the declared
  /// set here; the adapter's guarantees are then
  /// exactly the advertised ones.
  AisetRemoteDocumentApiStorage(this.config, {this.onAudit, AisetStorageCapabilities? advertisedCapabilities})
      : advertisedCapabilities = advertisedCapabilities == null
            ? null
            : _intersect(advertisedCapabilities, _capabilities);

  /// The profile configuration (transport seam, base path, document
  /// id, timeout, limits, headers).
  final AisetRemoteConfig config;

  /// The adapter's audit sink; payloads name routes, revisions
  /// and stable codes, never document content (`SPEC.md` amendment 26).
  final void Function(String name, Map<String, Object?> payload)? onAudit;

  /// The host-verified capability set, applied only in the
  /// LOWERING direction (see [_intersect]): a declaration
  /// can mark a flag `false` that the wire shape's static
  /// truth has `true` — e.g. a sharded deployment whose
  /// conditional check is not actually atomic is declared
  /// `conditionalWrite: false`, and the pipeline's
  /// single-writer gate then engages. A declaration can NEVER
  /// raise a flag this adapter has no code behind: the
  /// effective set is the AND of the two, and
  /// `SPEC.md` amendment 11 binds a promise to the CODE, not to
  /// an advertisement.
  ///
  /// RESERVED extension seam
  /// (DECISION(capability-advertisement-hook)): a future version can
  /// fill it from a `/document/capabilities` route or response
  /// headers WITHOUT changing this contract; until then
  /// only an explicit host declaration (an amendment-22
  /// "explicit configuration" — the baseline has no
  /// capability-advertisement route at all, verified against
  /// the full `httpd.py:196-320` table) may change a flag.
  final AisetStorageCapabilities? advertisedCapabilities;

  @override
  AisetStorageCapabilities get capabilities => _resolvedCapabilities;

  /// The wire shape's static truth (the constructor's
  /// [advertisedCapabilities] either leaves this or
  /// lowers it).
  static const AisetStorageCapabilities _capabilities = AisetStorageCapabilities(
    mode: StorageMode.remoteApi,
    // The profile's DEFINITION is that the server stores the
    // source (amendment 10); the durability boundary is the
    // server's, and the UI shows it as "remote backend".
    persistent: true,
    // `If-Match` / `If-None-Match: *` evaluated atomically by the
    // origin server against the resource's current representation —
    // standard HTTP conditional requests (RFC 9110 §8.14.2/§8.14.3),
    // the exact mechanism amendment 10 demands ("a
    // conditional save of the full candidate").
    conditionalWrite: true,
    // Same reason: the condition is checked and applied by the ONE
    // server that owns the resource, so any number of client
    // contexts (tabs, isolates, devices) race honestly against it
    // (amendment 8: "An adapter claiming concurrent-write support
    // MUST provide CAS or coordination"). A deployment that shards
    // one resource across servers without shared state
    // voids this; the note says so.
    crossContextConcurrency: true,
    // The server stores the EXACT bytes given and returns them
    // again — this profile's whole contract — and this
    // adapter sends and reads only raw bytes (never a
    // decode-encode round trip; the BOM rule is
    // [RemoteResponse.bodyBytes]'s above).
    sourcePreservation: true,
    // No backup / history / LKG route exists in THIS wire shape;
    // amendment 11 forbids imitating them from a local cache.
    backup: false,
    history: false,
    loadLkg: false,
    // No change-notification surface here either; external edits
    // are adopted by an explicit reread.
    changeNotifications: false,
    // The server stores whatever it is given — amendment 10:
    // "If a backend performs no descriptor validation, that MUST be
    // a declared capability and MUST NOT be presented as full
    // `aiset_service` compatibility". The library validates
    // locally; this flag is where that is DECLARED.
    validationAuthority: ValidationAuthority.none,
    note: 'document_api: dumb byte store over our own documented wire '
        'shape (no baseline counterpart); the SERVER owns '
        'conditional-write atomicity — a sharded server without shared '
        'state voids the cross-context promise; no backup/LKG in this '
        'wire version (see advertisedCapabilities for the future seam)',
  );

  // -- the port ----------------------------------------------------------

  @override
  Future<AisetStoredDocument> read() async {
    final answer = await _askRaw('GET', const {});
    switch (answer) {
      case RawOk(:final bytes, :final etag):
        return _documentFromBytes(bytes, etag);
      case RawAbsent():
        // ABSENT, observably: this wire shape answers a
        // clean 404 for absence. The port's established absence
        // signal is NOT_FOUND (as in aiset_storage_io's read).
        throw AisetFailure(
          AisetErrorCode.notFound,
          'The document is not stored yet',
          detail: 'HTTP 404 at the registered resource',
        );
      case RawFailure(:final failure):
        throw failure;
      case RawUncertain(:final reason):
        // A 5xx-ish or unreached GET. This is a STORAGE
        // failure and NEVER a NOT_FOUND — reading an
        // unreachable server as "document missing" is the
        // seed-overwrite footgun (`SPEC.md` amendment 11, STO-05;
        // amendment 10: "A network failure MUST NOT be treated as an
        // absent document").
        _audit('read_unreached', {'reason': reason});
        throw AisetFailure(
          AisetErrorCode.storageError,
          'The remote document store could not be read; an unreachable '
              'store is never an absent document (STO-05)',
          detail: reason,
        );
      case RawMalformed(:final reason):
        throw AisetFailure(
          AisetErrorCode.storageError,
          'The document resource answered outside the wire contract',
          detail: reason,
        );
      case RawPreconditionFailed():
        // Not reachable from GET (no condition sent).
        throw AisetFailure(
          AisetErrorCode.storageError,
          'Unexpected 412 on an unconditional read',
        );
    }
  }

  @override
  Future<AisetCommitResult> compareAndSwap({
    required String expectedRevision,
    required String sourceText,
  }) async {
    // Port precondition, same as the local adapters
    // (DECISION(port-contract),
    // `aiset_storage_io/lib/src/native_file_storage.dart:234-244`).
    if (expectedRevision.trim().isEmpty) {
      return const AisetCommitResult(
        AisetCommitStatus.rejected,
        detail: 'a conditional write requires the expected revision',
      );
    }
    final preflight = _preflightRefusal(sourceText);
    if (preflight != null) return preflight;
    final answer = await _askRaw('PUT', {'If-Match': _etagQuote(expectedRevision)}, sourceText);
    final outcome = _putOutcome(answer, createAttempt: false);
    if (outcome.status == AisetCommitStatus.revisionConflict && outcome.revision == null) {
      // 412 without a disclosed token: a conflict may carry the
      // stored revision; a best-effort follow-up GET establishes it
      // (its own failure simply omits the token — the conflict
      // already stands).
      final current = await _quietCurrentRevision();
      return AisetCommitResult(
        outcome.status,
        revision: current,
        detail: outcome.detail,
        report: outcome.report,
      );
    }
    return outcome;
  }

  @override
  Future<AisetCommitResult> createIfAbsent(String sourceText) async {
    final preflight = _preflightRefusal(sourceText);
    if (preflight != null) return preflight;
    // The conditional create: `If-None-Match: *` means "apply only
    // if there is no current representation", and a 412
    // means there is one — the existence check and the write are ONE
    // atomic operation at the server (RFC 9110 §8.14.3). This
    // is the "create-if-absent or an equivalent so two
    // launches do not overwrite each other" of `SPEC.md` amendment
    // 11, with NO read-then-write window and NO emulation.
    final answer = await _askRaw('PUT', {'If-None-Match': '*'}, sourceText);
    final outcome = _putOutcome(answer, createAttempt: true);
    if (outcome.status == AisetCommitStatus.revisionConflict) {
      // The create found an existing representation. The port's
      // answer is `alreadyExists` with the EXISTING revision, never
      // a conflict: nothing here expected a particular stored value.
      final current = await _quietCurrentRevision();
      return AisetCommitResult(
        AisetCommitStatus.alreadyExists,
        revision: current,
        detail: 'the document already exists; the create wrote nothing'
            '${current == null ? '' : ' (current revision $current)'}',
      );
    }
    return outcome;
  }

  // -- raw-route dispatch ------------------------------------------------

  /// Issues one raw document-route request. Unlike
  /// [RemoteCaller.ask], a 2xx is classified by STATUS, not
  /// by a JSON `ok` key (a raw byte store has no envelope to
  /// put it in), and response bytes/ETag travel in the
  /// returned [RawAnswer] — no shared mutable
  /// channel, so concurrent adapter calls cannot
  /// cross their bodies.
  ///
  /// The answer is buffered under [Limits.maxFileSize], the
  /// same budget [_preflightRefusal] applies to a candidate: the
  /// stored document is what comes back, and an over-large
  /// response stops the read instead of being allocated
  /// first. A breach is the `response-too-large` failed
  /// round trip, which [classifyRaw] reads as
  /// [RawUncertain] — so an over-budget acknowledgement of a
  /// conditional save is UNCERTAIN (re-read), never a refusal and
  /// never a repeated write.
  Future<RawAnswer> _askRaw(
    String method,
    Map<String, String> headers, [
    String? bodyText,
  ]) async {
    final response = await sendGuarded(
      config,
      method: method,
      suffix: '/document',
      query: {'document': config.documentId},
      bodyBytes: bodyText == null ? null : utf8Bytes(bodyText),
      contentType: 'application/octet-stream',
      extraHeaders: headers,
      maxResponseBytes: config.limits.maxFileSize,
    );
    return classifyRaw(response);
  }

  /// Post-commit classification helper: whether a
  /// 2xx success carried a usable revision token.
  AisetStoredDocument _documentFromBytes(List<int>? bytes, String? etag) {
    if (bytes == null) {
      // DECISION(doc-api-requires-response-bytes): hashing a
      // re-encoded string could disagree with the stored bytes (BOM
      // stripping), and amendment 3 binds the revision to the EXACT
      // bytes.
      throw AisetFailure(
        AisetErrorCode.storageError,
        'The document transport did not surface response bytes; the '
            'document_api profile needs them for the BOM-exact revision (the '
            'dart:io leaf and the shipped fake provide them)',
      );
    }
    final revision = sourceRevisionOfBytes(bytes);
    if (etag != null && etag != revision) {
      // The bytes and the token the server called them disagree:
      // something between us and the store rewrote or re-versioned
      // the body. A storage failure, and we wrote
      // nothing, so the previous version is intact.
      _audit('etag_mismatch', {'etag': etag, 'bytes': revision});
      throw AisetFailure(
        AisetErrorCode.storageError,
        'The ETag of the document response does not match the hash of its '
            'bytes; the body was altered in transit or the server violates the '
            'wire contract',
      );
    }
    final String text;
    try {
      text = decodeDocumentBytes(bytes);
    } on FormatException {
      throw AisetFailure(
        AisetErrorCode.storageError,
        'The stored document bytes are not valid UTF-8; corrupt bytes are not '
            'an absent document (STO-05)',
        detail: 'revision=$revision',
      );
    }
    return AisetStoredDocument(
      sourceText: text,
      revision: revision,
      loadedFrom: 'remote',
      metadata: const {'storage': 'document_api'},
    );
  }

  AisetCommitResult _putOutcome(RawAnswer answer, {required bool createAttempt}) {
    switch (answer) {
      case RawOk(:final etag):
        // The ONLY revision source on a PUT answer is the
        // `ETag` header: it is the token the
        // next GET will report. The response
        // BODY of a 2xx PUT is not the document (a server may
        // echo a status object, nothing, or anything),
        // so hashing it would commit a token that no
        // read can ever reproduce. A server that
        // omits the ETag cannot be confirmed with the
        // token this profile exists to hand back →
        // UNCERTAIN (re-read), never a guessed revision.
        final revision = etag != null && etag.isNotEmpty ? etag : null;
        if (revision == null) {
          // 2xx but no ETag and no bytes to hash: the save
          // cannot be confirmed with the token this profile exists
          // to hand back. UNCERTAIN forces the re-read; a
          // guessed revision would poison every later conditional.
          _audit('put_unconfirmable', {});
          return const AisetCommitResult(
            AisetCommitStatus.uncertain,
            detail: 'the conditional save answered 2xx without a usable ETag or '
                'body; re-read the state, do not repeat the write',
          );
        }
        return AisetCommitResult(AisetCommitStatus.committed, revision: revision);
      case RawPreconditionFailed():
        return AisetCommitResult(
          AisetCommitStatus.revisionConflict,
          detail: createAttempt
              ? 'the conditional create found an existing representation (412); '
                  'nothing was written'
              : 'the If-Match revision no longer matches (412); nothing '
                  'was written',
        );
      case RawAbsent():
        if (createAttempt) {
          // A server that answers 404 to the conditional
          // create instead of 412 does not implement this wire
          // shape's create; refuse honestly rather than
          // report a create that did not happen.
          _audit('create_unsupported', {'status': 404});
          throw AisetFailure(
            AisetErrorCode.unsupportedCapability,
            'This document_api server does not implement the conditional create '
                '(PUT with If-None-Match: *): it answered 404. Create-if-absent '
                'cannot be performed against it, and no emulation is honest',
          );
        }
        // If-Match against an ABSENT resource: no
        // expectation matches "no stored revision". The port's
        // established reading (DECISION(port-contract-cas-absent),
        // the native-file and localStorage adapters): a
        // conflict, and the initial create is the separate command.
        return const AisetCommitResult(
          AisetCommitStatus.revisionConflict,
          detail: 'the document does not exist yet; the initial create is the '
              'separate createIfAbsent command',
        );
      case RawFailure(:final failure, :final httpStatus):
        final code = failure.code;
        if (httpStatus >= 500 || kRemoteUncertainWriteCodes.contains(code)) {
          _audit('put_uncertain', {'code': code, 'status': httpStatus});
          return AisetCommitResult(
            AisetCommitStatus.uncertain,
            detail: 'the conditional save is not provably unwritten: the server '
                'answered $code (HTTP $httpStatus); re-read the state, do not '
                'repeat the write',
          );
        }
        return AisetCommitResult(
          AisetCommitStatus.rejected,
          detail: 'remote code $code (HTTP $httpStatus): ${failure.message}',
        );
      case RawUncertain(:final reason):
        // A timed-out conditional PUT is the amendment 8/10
        // indeterminate class: the condition may have matched and the
        // bytes may be stored. NEVER rejected, never retried.
        _audit('put_unreached', {'reason': reason});
        return AisetCommitResult(
          AisetCommitStatus.uncertain,
          detail: 'the conditional save did not verifiably complete ($reason); '
              're-read the state, do not repeat the write',
        );
      case RawMalformed(:final reason, :final status):
        if (status != null && status >= 500) {
          return AisetCommitResult(
            AisetCommitStatus.uncertain,
            detail: 'the conditional save answered unparseably at HTTP $status '
                '($reason); re-read the state, do not repeat the write',
          );
        }
        return AisetCommitResult(
          AisetCommitStatus.rejected,
          detail: 'the conditional save answered outside the wire contract '
              '($reason at HTTP ${status ?? '?'})',
        );
    }
  }

  AisetCommitResult? _preflightRefusal(String sourceText) {
    if (hasUnpairedSurrogate(sourceText)) {
      return const AisetCommitResult(
        AisetCommitStatus.rejected,
        detail: 'the candidate contains an unpaired surrogate; it cannot '
            'round-trip UTF-8 unchanged (DECISION(unpaired-surrogates), same '
            'reading as aiset_storage_web)',
      );
    }
    if (utf8Length(sourceText) > config.limits.maxFileSize) {
      return AisetCommitResult(
        AisetCommitStatus.rejected,
        detail: 'the candidate exceeds the ${config.limits.maxFileSize}-byte limit',
      );
    }
    return null;
  }

  /// The current stored revision by a plain GET, answering `null`
  /// on any failure — used only to ENRICH a conflict/
  /// alreadyExists answer; that verdict already stands and a second
  /// failing call must not replace it.
  Future<String?> _quietCurrentRevision() async {
    try {
      final answer = await _askRaw('GET', const {});
      if (answer case RawOk(:final bytes, :final etag)) {
        if (bytes != null) return sourceRevisionOfBytes(bytes);
        if (etag != null && etag.isNotEmpty) return etag;
      }
    } on Object {
      // By design: the enrichment read is best-effort.
    }
    return null;
  }

  void _audit(String name, Map<String, Object?> payload) =>
      onAudit?.call(name, {'document': config.documentId, ...payload});

  /// The effective capability set of a host
  /// declaration: a flag is promised ONLY
  /// when the wire shape's static truth AND the host's
  /// verification both say true. A
  /// declaration can therefore LOWER a flag
  /// (a server that turned out weaker than the contract) but never
  /// RAISE one: the adapter has no code behind a promise
  /// its methods do not implement (e.g. this profile
  /// exposes no LKG call, so no advertisement could make
  /// `loadLkg` honest here — amendment 11:
  /// "A missing capability MUST NOT be imitated").
  static AisetStorageCapabilities _intersect(
    AisetStorageCapabilities advertised,
    AisetStorageCapabilities baseline,
  ) =>
      AisetStorageCapabilities(
        mode: baseline.mode,
        persistent: advertised.persistent && baseline.persistent,
        conditionalWrite: advertised.conditionalWrite && baseline.conditionalWrite,
        crossContextConcurrency:
            advertised.crossContextConcurrency && baseline.crossContextConcurrency,
        sourcePreservation: advertised.sourcePreservation && baseline.sourcePreservation,
        backup: advertised.backup && baseline.backup,
        history: advertised.history && baseline.history,
        loadLkg: advertised.loadLkg && baseline.loadLkg,
        changeNotifications: advertised.changeNotifications && baseline.changeNotifications,
        validationAuthority: baseline.validationAuthority,
        note: advertised.note.isEmpty ? baseline.note : '${baseline.note} | ${advertised.note}',
      );

  /// The capability set the resolved combination yields
  /// (kept as a field so `capabilities` is a cheap
  /// getter).
  late final AisetStorageCapabilities _resolvedCapabilities =
      advertisedCapabilities ?? _capabilities;
}

/// The classification of one raw document-route response.
/// The response bytes and ETag travel in [RawOk] rather than in
/// adapter state, so two concurrent calls on
/// one adapter instance cannot cross their bodies.
sealed class RawAnswer {
  const RawAnswer();
}

/// A 2xx success. [bytes] is [RemoteResponse.bodyBytes]
/// (may be null if the transport did not surface them);
/// [etag] is the parsed `ETag`, if the server sent one.
final class RawOk extends RawAnswer {
  /// Wraps a success classification.
  const RawOk({this.bytes, this.etag});

  /// The response bytes, when the transport surfaced them.
  final List<int>? bytes;

  /// The parsed `ETag`, when the server sent one.
  final String? etag;
}

/// A clean 404: the resource is ABSENT.
final class RawAbsent extends RawAnswer {
  /// The absence verdict.
  const RawAbsent();
}

/// A 412 Precondition Failed: the `If-Match` /
/// `If-None-Match` condition did not hold. Nothing was written.
final class RawPreconditionFailed extends RawAnswer {
  /// The failed-condition verdict.
  const RawPreconditionFailed();
}

/// A non-2xx answer that carried the stable-code
/// error envelope (`SPEC.md` amendment 26).
final class RawFailure extends RawAnswer {
  /// Wraps the server's coded refusal.
  const RawFailure(this.failure, this.httpStatus);

  /// The failure with the stable code preserved.
  final AisetFailure failure;

  /// The HTTP status it arrived with.
  final int httpStatus;
}

/// No verified answer (transport failure), or a 5xx service-state
/// status: the profiles map a WRITE here to UNCERTAIN and a
/// READ to `STORAGE_ERROR` (STO-05).
final class RawUncertain extends RawAnswer {
  /// Wraps the no-verified-answer / service-state verdict.
  const RawUncertain(this.reason);

  /// A short transport reason or `http-<status>`.
  final String reason;
}

/// An answer that arrived but is outside the wire contract and
/// is neither of the above (an unreadable success body, an
/// unexpected status without an envelope).
final class RawMalformed extends RawAnswer {
  /// Wraps an out-of-contract answer.
  const RawMalformed(this.reason, {this.status});

  /// Which part of the contract was violated.
  final String reason;

  /// The HTTP status, when one arrived.
  final int? status;
}

/// Classifies a raw document-route [response] into a
/// [RawAnswer]. Public because a host transport
/// or a future profile reuses the same classification; the
/// profiles' port methods are the intended
/// entry points.
RawAnswer classifyRaw(RemoteResponse response) {
  if (!response.transportCompleted) {
    return RawUncertain(
      response.transportFailure.isEmpty ? 'transport-failure' : response.transportFailure,
    );
  }
  final status = response.status;
  if (status >= 200 && status < 300) {
    return RawOk(bytes: response.bodyBytes, etag: _unquoteEtag(response.headers['etag']));
  }
  if (status == 404) return const RawAbsent();
  if (status == 412) return const RawPreconditionFailed();
  // A refusal may still carry the stable-code envelope
  // (a gateway, a policy layer): read it if present.
  if (response.bodyText.trim().isNotEmpty) {
    final envelope = decodeEnvelope(response);
    if (envelope is RemoteAnswerError) {
      return RawFailure(envelope.failure, status);
    }
  }
  // 5xx is the service-state/uncertain class; anything else
  // that reached us but names no code is malformed.
  if (status >= 500) return RawUncertain('http-$status');
  return RawMalformed('http-$status', status: status);
}

/// The ETag quoted form of a revision token (RFC 9110 §8.8.3: entity
/// tags are quoted strings).
String _etagQuote(String revision) => '"$revision"';

String? _unquoteEtag(String? headerValue) {
  if (headerValue == null) return null;
  var value = headerValue.trim();
  if (value.startsWith('W/')) value = value.substring(2);
  if (value.length >= 2 && value.startsWith('"') && value.endsWith('"')) {
    value = value.substring(1, value.length - 1);
  }
  return value.isEmpty ? null : value;
}

/// The UTF-8 decode of stored document bytes that keeps a leading
/// byte order mark as the U+FEFF CHARACTER, so the text re-encodes
/// to the SAME bytes (`dart:convert`'s `utf8.decode` silently
/// STRIPS the mark, and the BOM would then vanish on the next save —
/// the executed baseline defect A42 this product does
/// not reproduce; the codec `aiset_storage_io` uses).
String decodeDocumentBytes(List<int> bytes) {
  final hasBom =
      bytes.length >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF;
  final body = hasBom ? bytes.sublist(3) : bytes;
  final text = utf8.decode(body);
  return hasBom ? '\uFEFF$text' : text;
}
