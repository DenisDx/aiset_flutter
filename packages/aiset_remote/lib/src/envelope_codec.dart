/// The JSON envelope codec shared by both remote profiles.
///
/// `SPEC.md` amendment 26 makes the 18 stable codes and their HTTP
/// statuses the interface contract, and amendment 22 binds
/// `aiset_remote` to the Python backend's envelopes.
/// This codec is the single place where the wire shape
/// and the core result classes meet:
///
/// * an error answer is the baseline envelope
///   `{"ok": false, "error": {"code": …, "message": …,
///   "issues": [ {path, rule, message, severity, line?, column?} ],
///   "detail": …}}` (`errors.py:75-84 to_envelope`, reached from
///   `httpd.py:151-152` `except AisetError: return _json(exc.
///   http_status, exc.to_envelope())`),
/// * a success answer is `{"ok": true, …}` — the same `ok` key on
///   every route (the `to_dict` methods of `service.py:163-321`),
/// * a body that is not the envelope, or an HTTP status
///   inconsistent with the envelope's own verdict, is a malformed
///   answer — the adapter then decides between
///   `STORAGE_ERROR` and UNCERTAIN, never a silent default.
///
/// The code/status pairing is validated against
/// [AisetErrorCode.httpStatus] (the Dart port of
/// `errors.py:28-47 HTTP_STATUS`, which that table must equal).
library;

import 'dart:convert';

import 'package:aiset_core/aiset_core.dart';

import 'remote_transport.dart';

/// One decoded answer.
sealed class RemoteAnswer {
  const RemoteAnswer();
}

/// The server answered with `{"ok": true, …}` within 2xx.
final class RemoteAnswerOk extends RemoteAnswer {
  /// Wraps the decoded success map.
  const RemoteAnswerOk(this.data, this.httpStatus);

  /// The envelope fields besides `ok`.
  final Map<String, Object?> data;

  /// The HTTP status the answer arrived with.
  final int httpStatus;
}

/// The server answered with the error envelope; [failure]
/// carries the stable code, issues and detail unchanged.
final class RemoteAnswerError extends RemoteAnswer {
  /// Wraps the decoded failure.
  const RemoteAnswerError(this.failure, this.httpStatus, {this.unknownCode});

  /// The failure in core form. When the server sent a code
  /// outside the base set of amendment 26, [AisetFailure.code] is
  /// `STORAGE_ERROR` (the honest "the backend refused
  /// with something we cannot name" reading) and the original
  /// string is kept in [unknownCode]: the core's
  /// [AisetFailure] contractually holds only the stable codes,
  /// so a namespaced code (amendment 26: network and
  /// AI errors get their own namespaces) must not be
  /// smuggled into it.
  final AisetFailure failure;

  /// The HTTP status the answer arrived with.
  final int httpStatus;

  /// The server's code when it is outside [AisetErrorCode.all],
  /// else `null`.
  final String? unknownCode;
}

/// The server never verifiably answered (transport failure, timeout,
/// cancellation) or answered with bytes that are not the contract's
/// envelope.
///
/// [unreached] tells the two classes apart:
/// `true` means no HTTP answer arrived at all
/// ([RemoteResponse.transportCompleted] was false) — the
/// only case an adapter may map to UNCERTAIN for a write or
/// `STORAGE_ERROR` for a read. `false` means a real HTTP answer
/// arrived but violates the envelope contract; that is always a
/// storage error (the server DID answer, so a write it
/// refused in an unreadable shape is at least known
/// NOT to have followed the success path — and
/// guessing success from unreadable bytes would be the very
/// conflation amendment 11 forbids).
final class RemoteAnswerMalformed extends RemoteAnswer {
  /// Describes a malformed answer.
  const RemoteAnswerMalformed(this.reason, {required this.unreached, this.status});

  /// A short reason: which part of the contract was violated.
  final String reason;

  /// Whether no server answer arrived at all.
  final bool unreached;

  /// The HTTP status, when one arrived.
  final int? status;
}

/// Decodes one [response] into a [RemoteAnswer].
///
/// The rules, each sourced from the baseline:
///
/// 1. `transportCompleted == false` → malformed with
///    `unreached: true` and the transport's own failure name.
/// 2. a 2xx body with `ok: true` → [RemoteAnswerOk].
/// 3. a body with `ok: false, error: {code: …}` →
///    [RemoteAnswerError], preserving the stable code. A code
///    outside the 18 base codes is kept in
///    [RemoteAnswerError.unknownCode] and reported as
///    `STORAGE_ERROR`, because the core refuses unknown codes
///    in [AisetFailure].
/// 4. a non-2xx status whose body is the error envelope →
///    [RemoteAnswerError] (the baseline's normal error shape:
///    `httpd.py:151-152` answers every `AisetError` with
///    `exc.http_status` plus `to_envelope()`).
/// 5. anything else — `ok: true` outside 2xx, a 2xx without
///    `ok`, a non-2xx without a decodable envelope, non-JSON
///    bytes — → malformed with `unreached: false`. A bare 404 in
///    particular is NOT read as "document absent": in the executed
///    baseline an absent FILE answers 500 + `STORAGE_ERROR`
///    (`store.py:195` raises `StorageError`, verified by
///    in-process probe) and only an UNREGISTERED document answers
///    404 + `NOT_FOUND` (`service.py:377`). Absence over the
///    wire is the `NOT_FOUND` envelope, never the status alone
///    (`SPEC.md` amendment 11, STO-05).
RemoteAnswer decodeEnvelope(RemoteResponse response) {
  if (!response.transportCompleted) {
    return RemoteAnswerMalformed(
      response.transportFailure.isEmpty ? 'transport-failure' : response.transportFailure,
      unreached: true,
    );
  }
  final Object? decoded;
  try {
    decoded = response.bodyText.isEmpty ? null : jsonDecode(response.bodyText);
  } on FormatException {
    return RemoteAnswerMalformed('body-is-not-json', unreached: false, status: response.status);
  }
  if (decoded is! Map) {
    return RemoteAnswerMalformed('body-is-not-an-envelope-object', unreached: false, status: response.status);
  }
  final envelope = decoded.cast<String, Object?>();
  final ok = envelope['ok'];
  final is2xx = response.status >= 200 && response.status < 300;
  if (ok == true) {
    if (!is2xx) {
      return RemoteAnswerMalformed('ok-true-outside-2xx', unreached: false, status: response.status);
    }
    return RemoteAnswerOk(envelope, response.status);
  }
  if (ok == false) {
    final error = envelope['error'];
    if (error is Map) {
      final fields = error.cast<String, Object?>();
      final code = fields['code'];
      if (code is String && code.isNotEmpty) {
        final issues = <AisetIssue>[
          for (final issue in fields['issues'] is List ? fields['issues'] as List : const [])
            if (issue is Map) _issueFromMap(issue.cast<String, Object?>()),
        ];
        final detail = fields['detail'] is String ? fields['detail'] as String : null;
        final message = fields['message'] is String ? fields['message'] as String : '';
        if (AisetErrorCode.all.contains(code)) {
          return RemoteAnswerError(
              AisetFailure(code, message, issues: issues, detail: detail), response.status);
        }
        // Amendment 26: namespaced codes exist; the core keeps
        // only the base 18 in AisetFailure, so the unknown code
        // travels beside it.
        return RemoteAnswerError(
          AisetFailure(AisetErrorCode.storageError, message, issues: issues,
              detail: detail == null ? 'remote code $code' : '$detail (remote code $code)'),
          response.status,
          unknownCode: code,
        );
      }
      return RemoteAnswerMalformed('error-envelope-missing-code', unreached: false, status: response.status);
    }
    return RemoteAnswerMalformed('error-envelope-missing-error-object', unreached: false, status: response.status);
  }
  return RemoteAnswerMalformed('envelope-missing-ok', unreached: false, status: response.status);
}

AisetIssue _issueFromMap(Map<String, Object?> map) {
  return AisetIssue(
    rule: map['rule'] is String ? map['rule'] as String : '',
    path: map['path'] is String ? map['path'] as String : '',
    message: map['message'] is String ? map['message'] as String : '',
    severity: map['severity'] == 'warning' ? AisetSeverity.warning : AisetSeverity.error,
    line: map['line'] is int ? map['line'] as int : null,
    column: map['column'] is int ? map['column'] as int : null,
  );
}

/// Whether the status [httpStatus] matches what the code maps to in
/// the shared table (`errors.py:28-47`,
/// `AisetErrorCode.httpStatus`). Tests use it to prove the
/// codec round-trips the baseline pairings (409 +
/// `REVISION_CONFLICT`, 428 + `REVISION_REQUIRED`, 500 +
/// `STORAGE_ERROR`, …) for every one of the 18 codes.
bool envelopeStatusMatchesCode(int httpStatus, String code) => AisetErrorCode.statusOf(code) == httpStatus;

/// Encodes an [AisetFailure] back into the baseline error envelope,
/// shape-identical to `AisetError.to_envelope()`
/// (`errors.py:75-84`). This is the half a Dart-side server or a
/// `host_api` bridge would use (`SPEC.md` amendment 22 keeps a Dart
/// HTTP SERVER out of scope; the shape is still needed for
/// round-trip tests and for the host bridge of slice 2E-c2).
Map<String, Object?> encodeErrorEnvelope(AisetFailure failure) => failure.toEnvelope();

/// The stable codes that, on a WRITE command's answer, put
/// the landing of the write in doubt rather than proving it
/// refused — the uncertain class of `SPEC.md` amendments 8
/// and 10.
///
/// The write-route order in the baseline (all
/// executed): permission (`service.py:771`)
/// → cached-pair check (`:774`, `:1326-1341`) →
/// candidate build + validation (`:776-798`, all-or-nothing,
/// file untouched) → sidecar
/// `flock` (`store.py:151-169`; a busy lock answers
/// `LOCK_TIMEOUT` provably BEFORE any write) → under-lock disk
/// re-compare (`service.py:802-811`, `REVISION_CONFLICT`)
/// → atomic replace (`store.py:303-348`; a failed
/// replace reports `uncertain: true`
/// (`store.py:343-348`) which `service.py:810-813` raises
/// as `StorageError` → `500 STORAGE_ERROR`) →
/// adopt + apply + notify + audit (`:816-835`; an
/// exception here is what `httpd.py:153-162` turns into a
/// `500 INTERNAL_ERROR` — the write DID land) →
/// response. `CALLBACK_TIMEOUT`
/// likewise belongs to the post-commit tail.
///
/// So the honest reading, per profile doc:
///
/// * `STORAGE_ERROR`, `INTERNAL_ERROR`, `CALLBACK_TIMEOUT`
///   → UNCERTAIN: they straddle the commit (the failed-replace
///   report and the post-commit crash both answer
///   with one of these, and no client can tell a refused
///   candidate from a crashed apply by the code alone).
/// * `LOCK_TIMEOUT` → REFUSED, not uncertain: the baseline
///   takes the sidecar `flock` BEFORE its critical
///   section (`service.py:802`, `store.py:151-169`), so a
///   lock-timeout answer provably never entered
///   the write — `rejected` with the stable code preserved
///   is the exact reading. (A proxy that
///   fabricates a 503 cannot forge the aiset
///   envelope's code; a 5xx without an envelope stays
///   the uncertain class, see `writeOutcome`.)
const Set<String> kRemoteUncertainWriteCodes = {
  AisetErrorCode.storageError,
  AisetErrorCode.internalError,
  AisetErrorCode.callbackTimeout,
};
