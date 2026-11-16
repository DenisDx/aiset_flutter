import 'dart:convert';

import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_remote/aiset_remote.dart';
import 'package:test/test.dart';

/// The envelope codec, asserted against the baseline's
/// executed contract.
///
/// Baseline sources (all the reference `aiset-python` clone @
/// d4adb45cff867811e69c7439f22a9df93b0d01a9,
/// confirmed by reading AND by the in-process
/// probes recorded in the slice report):
///
/// * `errors.py:75-84` `AisetError.to_envelope` →
///   `{"ok": false, "error": {"code", "message",
///   "issues"?, "detail"?}}`; issue fields
///   `validator.py:35-42` `ValueIssue.to_dict`
///   (`path, rule, message, severity, line?, column?`).
/// * `httpd.py:151-152` `except AisetError:
///   return _json(start_response, exc.http_status,
///   exc.to_envelope())` — every route's
///   failure half is that envelope at the
///   code's status.
/// * `httpd.py:153-162` the sanitizer's
///   INTERNAL_ERROR envelope carrying
///   `detail: type(exc).__name__` (executed shape
///   recorded in the probe output).
/// * The success half is `{"ok":
///   true, …}` on EVERY route (`service.py:176-321`
///   to_dict methods, executed).
void main() {
  group('error envelope codec', () {
    test('all 18 stable codes round-trip encode -> decode '
        '(SPEC.md amendment 26: the code set is the contract)', () {
      // Enumerating the CORE's code list is the point:
      // if the core ever grows a code,
      // this test fails until the codec table
      // (which must equal errors.py:28-47)
      // is checked, and the count check below
      // catches a silent shrink.
      expect(AisetErrorCode.all, hasLength(18));
      for (final code in AisetErrorCode.all) {
        final failure = AisetFailure(
          code, 'message for $code', detail: 'detail for $code');
        final envelope = encodeErrorEnvelope(failure);
        expect(envelope['ok'], isFalse, reason: code);
        final error = envelope['error']! as Map<String, Object?>;
        expect(error['code'], code);
        // The baseline's own status for the
        // code (errors.py:28-47 == AisetErrorCode.httpStatus).
        final status = AisetErrorCode.statusOf(code);
        final decoded = decodeEnvelope(RemoteResponse.http(status, bodyText: jsonEncode(envelope)));
        expect(decoded, isA<RemoteAnswerError>(), reason: code);
        decoded as RemoteAnswerError;
        expect(decoded.failure.code, code, reason: code);
        expect(decoded.httpStatus, status);
        expect(decoded.unknownCode, isNull, reason: code);
        expect(decoded.failure.detail, 'detail for $code');
        // The pairing check the profiles rely on.
        expect(envelopeStatusMatchesCode(status, code), isTrue, reason: code);
      }
    });

    test('the code/status table equals the baseline HTTP_STATUS '
        '(errors.py:28-47; pinned value-by-value)', () {
      // Executed baseline pairings (probes + reading):
      // a full pin of the table, so a
      // core-side typo would fail HERE, and the
      // codec's behavior is proven on the ones
      // the profiles actually route on.
      const baseline = <String, int>{
        'BAD_REQUEST': 400,
        'PARSE_ERROR': 400,
        'UNAUTHORIZED': 401,
        'FORBIDDEN': 403,
        'NOT_FOUND': 404,
        'REVISION_REQUIRED': 428,
        'REVISION_CONFLICT': 409,
        'COMMENT_PRESERVATION_CONFLICT': 409,
        'PAYLOAD_TOO_LARGE': 413,
        'VALIDATION_ERROR': 422,
        'INVALID_DESCRIPTOR': 422,
        'SECRET_ACCESS_DENIED': 403,
        'LOCK_TIMEOUT': 503,
        'CALLBACK_TIMEOUT': 504,
        'NO_VALID_BACKUP': 404,
        'STORAGE_ERROR': 500,
        'UNSUPPORTED_CAPABILITY': 501,
        'INTERNAL_ERROR': 500,
      };
      expect(baseline.keys, unorderedEquals(AisetErrorCode.all));
      for (final entry in baseline.entries) {
        expect(AisetErrorCode.statusOf(entry.key), entry.value, reason: entry.key);
      }
    });

    test('issues travel with their fields, including '
        'line/column and warning severity', () {
      // validator.py:35-42 ValueIssue.to_dict: line/column
      // only when not None; severity default "error".
      final failure = AisetFailure(
        AisetErrorCode.validationError,
        'Candidate configuration is invalid',
        issues: [
          const AisetIssue(rule: 'operation', path: '/nope', message: 'not declared'),
          const AisetIssue(
              rule: 'pattern',
              path: '/a/b',
              message: 'bad',
              severity: AisetSeverity.warning,
              line: 3,
              column: 7),
        ],
      );
      final decoded = decodeEnvelope(RemoteResponse.http(422, bodyText: jsonEncode(failure.toEnvelope())));
      final got = (decoded as RemoteAnswerError).failure;
      expect(got.code, AisetErrorCode.validationError);
      expect(got.issues, hasLength(2));
      expect(got.issues[0].rule, 'operation');
      expect(got.issues[0].path, '/nope');
      expect(got.issues[0].severity, AisetSeverity.error);
      expect(got.issues[0].line, isNull);
      expect(got.issues[1].severity, AisetSeverity.warning);
      expect(got.issues[1].line, 3);
      expect(got.issues[1].column, 7);
    });

    test('a NON-2xx ok:true answer is malformed '
        '(the ok key and the status must agree)', () {
      final answer = decodeEnvelope(
          RemoteResponse.http(500, bodyText: jsonEncode({'ok': true, 'document': 'd'})),
        );
      expect(answer, isA<RemoteAnswerMalformed>());
      expect((answer as RemoteAnswerMalformed).reason, 'ok-true-outside-2xx');
      expect(answer.unreached, isFalse);
    });

    test('a NAMESPACED code outside the 18 survives as '
        'unknownCode with STORAGE_ERROR beside it '
        '(SPEC.md amendment 26: network/AI codes have their own '
        'names)', () {
      final answer = decodeEnvelope(RemoteResponse.http(
        502,
        bodyText: jsonEncode({
          'ok': false,
          'error': {'code': 'NET_UPSTREAM_TIMEOUT', 'message': 'gateway'},
        }),
      ));
      expect(answer, isA<RemoteAnswerError>());
      answer as RemoteAnswerError;
      expect(answer.unknownCode, 'NET_UPSTREAM_TIMEOUT');
      expect(answer.failure.code, AisetErrorCode.storageError);
      expect(answer.failure.detail, contains('NET_UPSTREAM_TIMEOUT'));
      expect(answer.httpStatus, 502);
    });

    test('a bare 404 WITHOUT the envelope is malformed, '
        'NOT silently NOT_FOUND (STO-05: absence is the '
        'envelope/status pair the profile decides, never '
        'a codec guess)', () {
      final answer = decodeEnvelope(RemoteResponse.http(404));
      expect(answer, isA<RemoteAnswerMalformed>());
      // Empty body -> decoded null -> not an object.
      expect((answer as RemoteAnswerMalformed).reason, 'body-is-not-an-envelope-object');
    });

    test('an unreached transport is malformed with '
        'unreached=true and keeps the transport reason', () {
      final answer = decodeEnvelope(RemoteResponse.failed('timeout'));
      expect(answer, isA<RemoteAnswerMalformed>());
      expect((answer as RemoteAnswerMalformed).unreached, isTrue);
      expect(answer.reason, 'timeout');
      expect(answer.status, isNull);
    });

    test('a 2xx JSON array body is malformed: the envelope '
        'is an OBJECT', () {
      final answer = decodeEnvelope(RemoteResponse.http(200, bodyText: '[1,2]'));
      expect(answer, isA<RemoteAnswerMalformed>());
      expect((answer as RemoteAnswerMalformed).reason, 'body-is-not-an-envelope-object');
    });

    test('the executed sanitizer shape decodes: 500 + '
        'INTERNAL_ERROR + detail=<exception class name> '
        '(httpd.py:153-162)', () {
      // Probe output (slice report): the dispatcher's
      // blanket handler answers exactly this.
      final answer = decodeEnvelope(RemoteResponse.http(500, bodyText: jsonEncode({
        'ok': false,
        'error': {
          'code': 'INTERNAL_ERROR',
          'message': 'Unexpected server failure',
          'detail': 'ZeroDivisionError',
        },
      })));
      answer as RemoteAnswerError;
      expect(answer.failure.code, AisetErrorCode.internalError);
      expect(answer.failure.detail, 'ZeroDivisionError');
      // And the profiles map it to UNCERTAIN: the
      // sanitizer wraps the post-commit tail too
      // (service.py:816-835).
      expect(kRemoteUncertainWriteCodes, contains(AisetErrorCode.internalError));
    });
  });
}
