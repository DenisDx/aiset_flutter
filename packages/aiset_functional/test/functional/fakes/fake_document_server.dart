/// A stateful fake of the `document_api` WIRE SHAPE (the
/// `SPEC.md` amendment 10 dumb-storage contract this package
/// DEFINES — see the DECISION(profile-wire) class doc):
/// a byte store with standard HTTP conditionals.
///
/// Unlike `fake_smart_server.dart` there is no Python
/// counterpart to model: the baseline has no
/// dumb-storage routes (route table `httpd.py:196-320`).
/// What this fake pins is the WIRE CONTRACT of the
/// profile's own class doc:
///
/// * `GET  {base}/document` → 200 + raw bytes +
///   `ETag: "<sha256-of-bytes>"`; a clean 404 when the
///   document is absent (with or without an envelope body —
///   `strict404NoBody` exercises both);
/// * `PUT` + `If-Match: "<rev>"` → 2xx + new `ETag` on
///   success; 412 when the stored revision differs;
///   404 when the document is absent (no
///   non-empty expectation matches "no stored revision" —
///   DECISION(port-contract-cas-absent));
/// * `PUT` + `If-None-Match: *` → 201 + `ETag` when absent;
///   412 when a representation exists;
/// * a `PUT` with NO condition is refused (428
///   `REVISION_REQUIRED`): this wire shape has no
///   blind-write path at all —
///   amendment 8: "read plus unconditional write is not a
///   safe concurrent write";
/// * an `ETag` that does not match the hash of the
///   served bytes models the broken proxy the
///   profile must catch (`_documentFromBytes`'s mismatch
///   rule).
library;

import 'dart:convert';

import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_remote/aiset_remote.dart';

/// The BOM-KEEPING UTF-8 decode exported by the package's
/// document profile helper (the same
/// rule `aiset_storage_io` uses).

class FakeDocumentServer {
  FakeDocumentServer({
    this.base = '/api',
    this.documentId = 'd',
    String? text,
  }) : bytes = text == null ? null : utf8.encode(text);

  /// The API base the fake is routed at.
  final String base;

  /// The document id (sent as `?document=`; this fake
  /// hosts ONE document and ignores it, like a
  /// one-resource server).
  final String documentId;

  /// The stored BYTES, or `null` while ABSENT. The fake is
  /// a BYTE store by contract: it never
  /// decodes/re-encodes a PUT body, because
  /// Dart's `utf8.decode` STRIPS a leading BOM (the exact
  /// quirk `aiset_storage_io`'s codec works
  /// around) and a store that normalized bytes
  /// could not serve this profile's purpose.
  List<int>? bytes;

  /// The stored text, decoded with the
  /// BOM-KEEPING rule, or `null` while ABSENT. Invalid
  /// UTF-8 decodes to `null` rather than throwing
  /// (the corrupt-bytes path is what
  /// the profile-side tests inject).
  String? get text {
    final stored = bytes;
    if (stored == null) return null;
    try {
      return decodeDocumentBytes(stored);
    } on FormatException {
      return null;
    }
  }

  /// The revision token of the stored bytes.
  String? get revision =>
      bytes == null ? null : sourceRevisionOfBytes(bytes!);

  /// When true, the absent-GET answers a BARE 404 with no
  /// envelope body at all (the codec cannot read an
  /// absence out of a bare status, and the
  /// profile decides it — this switch pins that
  /// both shapes behave the same).
  bool strict404NoBody = false;

  /// When a non-null ETag, the GET answers
  /// with THAT token instead of the honest hash —
  /// the broken-proxy injection.
  String? fakeEtag;

  /// Requests received, in order.
  final List<RemoteRequest> requests = [];

  /// A per-request override applied BEFORE the normal behavior
  /// (transport failures, hangs, 500s, the
  /// 2xx-without-usable-ETag case). Returning `null` falls
  /// through.
  RemoteResponse? Function(RemoteRequest request)? intercept;

  /// Routes this fake into [fake].
  void wire(AisetFakeTransport fake) {
    fake.route('GET', '$base/document', _handle);
    fake.route('PUT', '$base/document', _handle);
  }

  RemoteResponse _handle(RemoteRequest request) {
    requests.add(request);
    final override = intercept?.call(request);
    if (override != null) return override;
    return request.method == 'GET' ? _get() : _put(request);
  }

  RemoteResponse _get() {
    final stored = bytes;
    if (stored == null) {
      if (strict404NoBody) return RemoteResponse.http(404);
      return _error(404, 'NOT_FOUND', 'The document is not stored');
    }
    final honest = sourceRevisionOfBytes(stored);
    return RemoteResponse.http(
      200,
      bodyText: decodeDocumentBytes(stored),
      bodyBytes: stored,
      headers: {'etag': '"${fakeEtag ?? honest}"'},
    );
  }

  RemoteResponse _put(RemoteRequest request) {
    final ifMatch = request.headers['If-Match'];
    final ifNoneStar = request.headers['If-None-Match'] == '*';
    final sent = request.bodyBytes;
    if (sent == null) {
      return _error(400, 'BAD_REQUEST', 'the conditional save carries the raw bytes');
    }
    final current = revision;
    if (ifNoneStar) {
      if (bytes != null) {
        // The conditional create found an existing
        // representation: nothing written (RFC 9110
        // §8.14.3 If-None-Match:* semantics).
        return _error(412, 'REVISION_CONFLICT', 'a representation already exists');
      }
      bytes = sent;
      return _stored(201);
    }
    if (ifMatch != null) {
      final wanted = ifMatch.replaceAll('"', '');
      if (current == null) {
        // If-Match against an absent resource: no
        // expectation matches "no stored revision".
        return _error(404, 'NOT_FOUND', 'The document is not stored');
      }
      if (current != wanted) {
        return _error(412, 'REVISION_CONFLICT', 'the If-Match revision is stale',
            detail: 'current=$current client=$wanted');
      }
      bytes = sent;
      return _stored(200);
    }
    // A blind PUT is not part of this wire shape:
    // amendment 8 — "read plus unconditional write is not a
    // safe concurrent write"; a server offering one
    // would invite the lost update the profile
    // exists to prevent.
    return _error(428, 'REVISION_REQUIRED',
        'a conditional save requires If-Match or If-None-Match: *');
  }

  RemoteResponse _stored(int status) {
    final token = sourceRevisionOfBytes(bytes!);
    // A realistic conditional-save answer: a small
    // status JSON body, the new ETag in the
    // headers, and NOT the document echoed as the raw
    // body. If the profile ever hashed a PUT
    // response body into a revision, the
    // round-trip test's `stored.revision ==
    // result.revision` assertion fails here.
    return RemoteResponse.http(
      status,
      bodyText: jsonEncode({'etag': token}),
      bodyBytes: utf8.encode(jsonEncode({'etag': token})),
      headers: {'etag': '"$token"'},
    );
  }

  RemoteResponse _error(int status, String code, String message, {String? detail}) =>
      RemoteResponse.http(status, bodyText: jsonEncode({
        'ok': false,
        'error': {
          'code': code,
          'message': message,
          'detail': ?detail,
        },
      }));
}
