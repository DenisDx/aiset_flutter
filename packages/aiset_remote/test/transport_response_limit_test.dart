/// `proposal_1.md` item #4: the transport must bound response
/// buffering WHILE it reads, and a breach must be a value-free
/// bounded failure that keeps the uncertain-write rule (amendment 8)
/// and the STO-05 separation (amendment 11).
///
/// The read/budget logic lives in `lib/src/response_buffer.dart`
/// (`BoundedBodyRead`) so it is testable with no server, no socket and no
/// timer: it takes any `Stream<List<int>>`. The `dart:io` leaf is
/// then checked end-to-end against a loopback `HttpServer`, which is the
/// only way to observe a REAL chunked response with no declared length.
///
/// Anti-vacuity, stated where it is pinned:
/// * every "stops at the budget" assertion has a paired
///   "the same body one byte under the budget works" assertion,
///   and the unconsumed tail is a distinctive byte (`_tailByte`) whose
///   absence in the result is asserted;
/// * the chunked case is bounded by a body whose length the
///   server never declares, so no `Content-Length` pre-check can be what
///   makes it pass.
library;

import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_remote/aiset_remote.dart';
import 'package:aiset_remote/src/response_buffer.dart';
import 'package:test/test.dart';

import 'test_utils/fake_document_server.dart';
import 'test_utils/fake_smart_server.dart';

/// The byte the refused tails are filled with: finding it anywhere in a
/// result means the read did NOT stop at the budget.
const int _tailByte = 0x5A; // 'Z'

/// The BOM- and multi-byte-bearing document the loopback server serves. Its
/// exact UTF-8 length is the at-limit budget of the boundary tests.
final List<int> _servedDocument =
    utf8.encode('\uFEFF{"greeting":"serà é ✓","pad":"${'x' * 512}"}');

/// A `List<int>` that counts every element read out of it, so a test can say
/// "the budget tripped before a single byte of this chunk was copied"
/// instead of guessing at it.
final class _CountingBytes extends ListBase<int> {
  _CountingBytes(this._source);

  final List<int> _source;

  int _read = 0;

  /// How many elements have been copied out.
  int get reads => _read;

  @override
  int get length => _source.length;

  @override
  set length(int value) => _source.length = value;

  @override
  int operator [](int index) {
    _read++;
    return _source[index];
  }

  @override
  void operator []=(int index, int value) => _source[index] = value;
}

void main() {
  group('BoundedBodyRead enforces the budget while reading', () {
    test('a body under the budget arrives byte-for-byte, undecoded', () async {
      final body = utf8.encode('\uFEFF{"a":"é"}');
      final read = BoundedBodyRead(Stream.value(body), maxResponseBytes: 1 << 20);
      final result = await read.future;
      expect(result, isA<ResponseBodyOk>());
      expect((result as ResponseBodyOk).bytes, equals(body),
          reason: 'the raw bytes, with the BOM, are not transformed here');
    });

    test('a body EXACTLY at the budget is accepted (the bound is inclusive)',
        () async {
      final read = BoundedBodyRead(Stream.value(List<int>.filled(64, 0x41)),
          maxResponseBytes: 64);
      expect(await read.future, isA<ResponseBodyOk>());
    });

    test('a declared Content-Length over the budget is refused before a single '
        'chunk is pulled', () async {
      final controller = StreamController<List<int>>(sync: true);
      final first = _CountingBytes(List<int>.filled(16, 0x41));
      final read = BoundedBodyRead(controller.stream,
          maxResponseBytes: 100, declaredContentLength: 5000);
      controller.add(first);
      final result = await read.future;
      expect(result, isA<ResponseBodyTooLarge>());
      expect((result as ResponseBodyTooLarge).acceptedBytes, 0);
      expect(first.reads, 0, reason: 'the declared length alone refused it');
      expect(controller.hasListener, isFalse,
          reason: 'an over-budget declared length must not start a read at all');
      // NOTE: deliberately not `await controller.close()` — a
      // controller that never had a listener never signals
      // done, which would hang the test rather than prove anything.
    });

    test('a CHUNKED response (no declared length) that streams past the budget '
        'stops at the crossing and cancels the subscription', () async {
      final controller = StreamController<List<int>>(sync: true);
      final accepted = _CountingBytes(List<int>.filled(60, 0x41));
      final crossing = _CountingBytes(List<int>.filled(60, 0x42));
      final tail = _CountingBytes(List<int>.filled(1 << 20, _tailByte));
      final read = BoundedBodyRead(controller.stream,
          maxResponseBytes: 100, declaredContentLength: -1);
      final verdict = read.future;
      controller.add(accepted);
      expect(read.acceptedBytes, 60);
      controller.add(crossing);
      final result = await verdict;
      expect(result, isA<ResponseBodyTooLarge>());
      expect((result as ResponseBodyTooLarge).acceptedBytes, 60,
          reason: 'only what fit was kept — nothing was truncated silently '
              'and passed off as a whole body');
      expect(crossing.reads, 0,
          reason: 'the chunk that crossed is refused BEFORE a byte of it is copied');
      controller.add(tail);
      expect(tail.reads, 0, reason: 'the rest of the body was never pulled');
      expect(read.acceptedBytes, 60, reason: 'the buffer did not grow one more byte');
      expect(controller.hasListener, isFalse, reason: 'the subscription was cancelled');
      await read.cancel();
      await controller.close();
    });

    test('the buffer never grows past the budget, even one far '
        'below the allocation floor', () async {
      final controller = StreamController<List<int>>(sync: true);
      final read = BoundedBodyRead(controller.stream, maxResponseBytes: 8);
      controller.add(List<int>.filled(4, 0x41));
      controller.add(List<int>.filled(4, 0x42));
      // The synchronous controller delivers both adds on the
      // spot; closing is what makes the body END.
      await controller.close();
      final result = await read.future;
      expect(result, isA<ResponseBodyOk>());
      expect((result as ResponseBodyOk).bytes,
          equals(const [0x41, 0x41, 0x41, 0x41, 0x42, 0x42, 0x42, 0x42]));
    });

    test('a null budget is the caller’s explicit opt-out: the whole body is '
        'accumulated', () async {
      final read = BoundedBodyRead(
          Stream.value(List<int>.filled(300000, 0x41)), maxResponseBytes: null);
      final result = await read.future;
      expect((result as ResponseBodyOk).bytes, hasLength(300000));
    });

    test('an empty body is an empty buffer, not a failure', () async {
      final read = BoundedBodyRead(Stream.value(<int>[]), maxResponseBytes: 100);
      expect((await read.future as ResponseBodyOk).bytes, isEmpty);
    });

    test('a stream error propagates so the caller classifies it as a transport '
        'error, never as a body', () async {
      final controller = StreamController<List<int>>(sync: true);
      final read = BoundedBodyRead(controller.stream, maxResponseBytes: 100);
      final verdict = read.future;
      controller.addError(const SocketException('probe'));
      await expectLater(verdict, throwsA(isA<SocketException>()));
      await read.cancel();
      await controller.close();
    });

    test('cancel() is idempotent and safe after the read finished', () async {
      final read =
          BoundedBodyRead(Stream.value(List<int>.filled(4, 1)), maxResponseBytes: 100);
      await read.future;
      await read.cancel();
      await read.cancel();
    });
  });

  group('the breach surfaces as the bounded failure, never a status', () {
    test('the failure record carries the stable token, no status, no bytes, '
        'no content', () {
      final response = RemoteResponse.failed(kRemoteResponseTooLarge);
      expect(response.transportCompleted, isFalse,
          reason: 'a read that stopped is a round trip that did not complete');
      expect(response.transportFailure, 'response-too-large');
      expect(response.status, 0, reason: 'no fabricated HTTP status');
      expect(response.bodyBytes, isNull);
      expect(response.bodyText, isEmpty);
      expect(response.headers, isEmpty);
      expect(response.toString(), isNot(contains(String.fromCharCode(_tailByte))));
      expect(kRemoteResponseTooLarge, isNot(contains(RegExp(r'\d'))),
          reason: 'the token names no byte count and no size');
    });

    test('classifyRaw puts it in the same RawUncertain class as a timeout '
        '(STO-05: an unreached answer is never a server verdict)', () {
      final answer = classifyRaw(RemoteResponse.failed(kRemoteResponseTooLarge));
      expect(answer, isA<RawUncertain>());
      expect((answer as RawUncertain).reason, kRemoteResponseTooLarge);
    });

    test('decodeEnvelope marks it unreached, so the envelope profile cannot read '
        'it as a refusal', () {
      final answer = decodeEnvelope(RemoteResponse.failed(kRemoteResponseTooLarge));
      expect(answer, isA<RemoteAnswerMalformed>());
      expect((answer as RemoteAnswerMalformed).unreached, isTrue);
      expect(answer.reason, kRemoteResponseTooLarge);
    });
  });

  group('the caller’s Limits are the budget the transport is told', () {
    test('the raw document route budgets its answer with Limits.maxFileSize',
        () async {
      final transport = _RecordingTransport(
          (_) => RemoteResponse.http(200, bodyBytes: utf8.encode('{"a":1}')));
      final storage = AisetRemoteDocumentApiStorage(AisetRemoteConfig(
        transport: transport,
        base: '/api',
        documentId: 'd',
        limits: const Limits(maxFileSize: 4321, maxBodySize: 9876),
      ));
      final stored = await storage.read();
      expect(transport.requests.single.maxResponseBytes, 4321,
          reason: 'maxFileSize: the answer IS a stored document');
      expect(stored.sourceText, '{"a":1}');
      expect(stored.revision, sourceRevisionOfBytes(utf8.encode('{"a":1}')));
    });

    test('an envelope route budgets its answer with Limits.maxBodySize', () async {
      final server = FakeSmartServer(text: '{"a":"one"}');
      final fake = AisetFakeTransport();
      server.wire(fake);
      final storage = AisetRemoteServiceStorage(AisetRemoteConfig(
        transport: fake,
        base: '/api/settings',
        documentId: 'd',
        limits: const Limits(maxFileSize: 4321, maxBodySize: 9876),
      ));
      final stored = await storage.read();
      expect(stored.sourceText, '{"a":"one"}');
      expect(fake.requests, isNotEmpty);
      for (final request in fake.requests) {
        expect(request.maxResponseBytes, 9876,
            reason: 'maxBodySize: the answer is a service body, and EVERY '
                'envelope route carries the budget');
      }
    });

    test('a RemoteRequest with no budget set keeps the transport policy-free '
        '(null, so a host transport applies its own rule)', () async {
      final transport =
          _RecordingTransport((_) => RemoteResponse.http(200, bodyText: '{"ok":true}'));
      await transport.send(RemoteRequest(method: 'GET', path: '/x'));
      expect(transport.requests.single.maxResponseBytes, isNull);
    });
  });

  group('bodyText is decoded only where the consumer needs it', () {
    test('a byte-only response is not read at all until its text is asked for',
        () {
      final raw = utf8.encode('\uFEFF{"a":"é"}');
      final counted = _CountingBytes(raw);
      final response = RemoteResponse.http(200, bodyBytes: counted);
      expect(response.bodyBytes, same(counted));
      expect(response.transportCompleted, isTrue);
      expect(counted.reads, 0,
          reason: 'constructing the answer must not pay for a decoded copy '
              'of the body the raw path never asked for');
      expect(response.bodyText, isNotEmpty);
      expect(counted.reads, greaterThan(0),
          reason: 'the first text access is what decodes');
      // The documented split: the BYTES are authoritative and
      // exact, the convenience TEXT may drop the mark
      // (`utf8.decode` strips a leading BOM). The raw path never
      // uses bodyText, so this cannot corrupt a document;
      // decodeDocumentBytes is what keeps the BOM.
      expect(response.bodyText, utf8.decode(raw, allowMalformed: true));
      expect(response.bodyText, isNot(startsWith('\uFEFF')));
      expect(decodeDocumentBytes(response.bodyBytes!),
          startsWith('\uFEFF'));
    });

    test('the lazy decode happens ONCE and is memoized', () {
      final raw = utf8.encode('{"a":"é"}');
      final counted = _CountingBytes(raw);
      final response = RemoteResponse.http(200, bodyBytes: counted);
      final first = response.bodyText;
      final afterFirst = counted.reads;
      expect(afterFirst, greaterThan(0));
      expect(response.bodyText, first);
      expect(response.bodyText, first);
      expect(counted.reads, afterFirst,
          reason: 'repeated text access does not re-read or re-decode the body');
    });

    test('a transport that supplies text keeps it verbatim, and bytes stay '
        'authoritative and separate', () {
      final raw = utf8.encode('\uFEFF{"a":1}');
      final response =
          RemoteResponse.http(200, bodyText: '{"a":1}', bodyBytes: raw);
      expect(response.bodyText, '{"a":1}');
      expect(response.bodyBytes, equals(raw),
          reason: 'the BOM is intact in the bytes the profile hashes');
      expect(sourceRevisionOfBytes(response.bodyBytes!),
          sourceRevisionOfBytes(raw));
    });

    test('the document profile turns the served bytes back into BOM-exact text '
        'and re-hashes them against the ETag', () async {
      final stored = '\uFEFF{"a":"é"}';
      final bytes = utf8.encode(stored);
      final transport = _RecordingTransport((_) => RemoteResponse.http(
            200,
            bodyBytes: bytes,
            headers: {'etag': '"${sourceRevisionOfBytes(bytes)}"'},
          ));
      final storage = AisetRemoteDocumentApiStorage(
          AisetRemoteConfig(transport: transport, base: '/api', documentId: 'd'));
      final result = await storage.read();
      expect(result.sourceText, stored, reason: 'the leading BOM survives as a character');
      expect(utf8.encode(result.sourceText), equals(bytes),
          reason: 're-encoding hands the same bytes back');
      expect(transport.requests.single.bodyBytes, isNull);
    });

    test('the envelope path still gets valid JSON text', () async {
      final response =
          RemoteResponse.http(200, bodyBytes: utf8.encode('{"ok":true,"v":[1,2]}'));
      final answer = decodeEnvelope(response);
      expect(answer, isA<RemoteAnswerOk>());
      expect((answer as RemoteAnswerOk).data['v'], [1, 2]);
      expect(response.decodeJson(), isA<Map<String, Object?>>());
    });
  });

  group('an over-budget acknowledgement stays UNCERTAIN (amendment 8)', () {
    test('document_api: the over-budget PUT ACK is uncertain with exactly ONE '
        'PUT, and the diagnostic names no content', () async {
      final server = FakeDocumentServer(text: '{"a":"one"}');
      final fake = AisetFakeTransport();
      server.wire(fake);
      server.intercept = (request) => request.method == 'PUT'
          ? RemoteResponse.failed(kRemoteResponseTooLarge)
          : null;
      final audit = <String, Map<String, Object?>>{};
      final storage = AisetRemoteDocumentApiStorage(
        AisetRemoteConfig(transport: fake, base: '/api', documentId: 'd'),
        onAudit: (name, payload) => audit[name] = payload,
      );
      final current = await storage.read();
      final result = await storage.compareAndSwap(
        expectedRevision: current.revision,
        sourceText: '{"a":"two"}',
      );
      expect(result.status, AisetCommitStatus.uncertain);
      expect(result.detail, allOf(contains(kRemoteResponseTooLarge), contains('do not repeat')));
      expect(result.detail, isNot(contains('one')),
          reason: 'the detail names the reason, not the response body');
      final puts = fake.requests.where((r) => r.method == 'PUT').toList();
      expect(puts, hasLength(1), reason: 'the write was not auto-repeated');
      expect(puts.single.maxResponseBytes, isNotNull,
          reason: 'the save request carried the byte budget too');
      expect(audit.keys, contains('put_unreached'));
      expect(audit['put_unreached'], {'document': 'd', 'reason': kRemoteResponseTooLarge});
      // The fake stored nothing new — and that is exactly what the client
      // CANNOT know, which is why the answer is not a refusal.
      expect(server.text, '{"a":"one"}');
      expect(server.revision, current.revision);
    });

    test('aiset_service: the over-budget /operations ACK is uncertain with '
        'exactly ONE operations POST', () async {
      final server = FakeSmartServer(text: '{\n    "a": "one"\n}');
      final fake = AisetFakeTransport();
      server.wire(fake);
      server.intercept = (request) => request.method == 'POST' && request.path.endsWith('/operations')
          ? RemoteResponse.failed(kRemoteResponseTooLarge)
          : null;
      final audit = <String>[];
      final storage = AisetRemoteServiceStorage(
        AisetRemoteConfig(transport: fake, base: '/api/settings', documentId: 'd'),
        onAudit: (name, payload) => audit.add(name),
      );
      final current = await storage.read();
      final result = await storage.compareAndSwap(
        expectedRevision: current.revision,
        sourceText: '{\n    "a": "two"\n}',
      );
      expect(result.status, AisetCommitStatus.uncertain);
      expect(result.detail, allOf(contains(kRemoteResponseTooLarge), contains('do not repeat')));
      expect(fake.requests.where((r) => r.path.endsWith('/operations')), hasLength(1),
          reason: 'no auto-repeat of a command that may have landed');
      expect(audit, contains('command_unreached'));
      expect(server.text, '{\n    "a": "one"\n}');
    });

    test('an over-budget READ is a storage failure, never an absence '
        '(no seeding over a live document, STO-05)', () async {
      final server = FakeDocumentServer(text: '{"a":"one"}');
      final fake = AisetFakeTransport();
      server.wire(fake);
      server.intercept = (_) => RemoteResponse.failed(kRemoteResponseTooLarge);
      final storage = AisetRemoteDocumentApiStorage(
          AisetRemoteConfig(transport: fake, base: '/api', documentId: 'd'));
      await expectLater(
        storage.read(),
        throwsA(isA<AisetFailure>()
            .having((f) => f.code, 'code', AisetErrorCode.storageError)
            .having((f) => f.detail, 'detail', kRemoteResponseTooLarge)),
      );
      expect(fake.requests, hasLength(1));
    });
  });

  group('the dart:io leaf, against a loopback server', () {
    late HttpServer server;
    late String endpoint;
    final hits = <String, int>{};

    setUp(() async {
      hits.clear();
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      endpoint = 'http://${server.address.host}:${server.port}';
      unawaited(() async {
        await for (final request in server) {
          final route = request.uri.path;
          hits[route] = (hits[route] ?? 0) + 1;
          // A client that stops mid-body destroys the socket, so
          // the server's own writes fail: that is the
          // behavior under test, not a fixture error.
          try {
            await _answer(request, route);
          } on Object {
            // ignored on purpose (see above).
          }
        }
      }());
    });

    tearDown(() async {
      await server.close(force: true);
    });

    test('a CHUNKED response with no declared length is bounded: the read '
        'stops at the budget and reports the failed round trip with no status '
        'and no content', () async {
      final transport = createAisetHttpTransport(endpoint: endpoint);
      final response = await transport.send(RemoteRequest(
        method: 'GET',
        path: '/chunked',
        maxResponseBytes: 8192,
      ));
      expect(response.transportCompleted, isFalse);
      expect(response.transportFailure, kRemoteResponseTooLarge);
      expect(response.status, 0, reason: 'no fabricated HTTP status');
      expect(response.bodyBytes, isNull);
      expect(response.bodyText, isEmpty, reason: 'no partial body survived');
      expect(hits['/chunked'], 1, reason: 'the client did not re-send');
      // The fixture really is far bigger than the budget, so a
      // missing mid-stream check would have accumulated it and
      // answered 200.
      expect(_chunkedBodyLength, greaterThan(8192 * 4));
    });

    test('the SAME body with the budget raised above it arrives whole and '
        'byte-for-byte exact (anti-vacuity pair of the test '
        'above)', () async {
      final transport = createAisetHttpTransport(endpoint: endpoint);
      final response = await transport.send(RemoteRequest(
        method: 'GET',
        path: '/chunked',
        maxResponseBytes: _chunkedBodyLength,
      ));
      expect(response.transportCompleted, isTrue);
      expect(response.status, 200);
      expect(response.bodyBytes, hasLength(_chunkedBodyLength));
      final expected = <int>[
        ..._chunkedPrefixBytes,
        ...List<int>.filled(40 * 4096, 0x61),
        ...utf8.encode(_chunkedSuffix),
      ];
      expect(response.bodyBytes, equals(expected),
          reason: 'the whole body, byte-for-byte, BOM included');
    });

    test('a declared-length response EXACTLY at the budget works, with the BOM '
        'and every multi-byte sequence intact', () async {
      final transport = createAisetHttpTransport(endpoint: endpoint);
      final response = await transport.send(RemoteRequest(
        method: 'GET',
        path: '/document',
        maxResponseBytes: _servedDocument.length,
      ));
      expect(response.transportCompleted, isTrue);
      expect(response.status, 200);
      expect(response.bodyBytes, equals(_servedDocument));
      expect(response.bodyBytes!.sublist(0, 3), equals(const [0xEF, 0xBB, 0xBF]),
          reason: 'the leading UTF-8 BOM is preserved byte-for-byte');
      expect(sourceRevisionOfBytes(response.bodyBytes!),
          sourceRevisionOfBytes(_servedDocument));
      expect(utf8.encode(decodeDocumentBytes(response.bodyBytes!)),
          equals(_servedDocument),
          reason: 'decode→encode returns the same bytes, so the ETag '
              're-hash of the document_profile contract holds');
    });

    test('the SAME declared-length response one byte OVER the budget is '
        'the bounded failure', () async {
      final transport = createAisetHttpTransport(endpoint: endpoint);
      final response = await transport.send(RemoteRequest(
        method: 'GET',
        path: '/document',
        maxResponseBytes: _servedDocument.length - 1,
      ));
      expect(response.transportCompleted, isFalse);
      expect(response.transportFailure, kRemoteResponseTooLarge);
      expect(response.status, 0);
      expect(response.bodyBytes, isNull, reason: 'the partial body is not handed back');
    });

    test('a null budget is the documented opt-out and the full chunked body '
        'still arrives', () async {
      final transport = createAisetHttpTransport(endpoint: endpoint);
      // No budget argument at all: the field's null default is
      // the documented opt-out.
      final response =
          await transport.send(RemoteRequest(method: 'GET', path: '/chunked'));
      expect(response.transportCompleted, isTrue);
      expect(response.bodyBytes, hasLength(_chunkedBodyLength));
    });

    test('the profile over the real leaf: an over-budget document read is a '
        'STORAGE_ERROR naming the token, with no content in '
        'the failure or the audit event', () async {
      final audit = <List<Object?>>[];
      final storage = AisetRemoteDocumentApiStorage(
        AisetRemoteConfig(
          transport: createAisetHttpTransport(endpoint: endpoint),
          base: '',
          documentId: 'd',
          // Smaller than the served document: the answer trips the
          // budget on its way in.
          limits: const Limits(maxFileSize: 16),
        ),
        onAudit: (name, payload) => audit.add([name, payload]),
      );
      Object? caught;
      try {
        await storage.read();
      } on Object catch (error) {
        caught = error;
      }
      expect(caught, isA<AisetFailure>());
      final failure = caught! as AisetFailure;
      expect(failure.code, AisetErrorCode.storageError,
          reason: 'never NOT_FOUND: an unreadable answer is not an absent document');
      expect(failure.detail, kRemoteResponseTooLarge);
      expect('${failure.message}${failure.detail}${failure.issues}',
          isNot(contains('serà')), reason: 'no response content in the diagnostic');
      expect('${failure.message}${failure.detail}', isNot(contains('xxx')),
          reason: 'no response content in the diagnostic');
      expect(audit.map((e) => e.first), contains('read_unreached'));
      expect(
        audit.where((e) => e.first == 'read_unreached').map((e) => jsonEncode(e.last)),
        everyElement(allOf(contains(kRemoteResponseTooLarge), isNot(contains('serà')))),
      );
    });

    test('the profile over the real leaf: an over-budget conditional-save ACK '
        'is UNCERTAIN, the PUT is not repeated, and the ACK content stays out '
        'of the diagnostic', () async {
      final storage = AisetRemoteDocumentApiStorage(AisetRemoteConfig(
        transport: createAisetHttpTransport(endpoint: endpoint),
        base: '',
        documentId: 'd',
        // Big enough for the read, far too small for the 200 000-byte ACK.
        limits: const Limits(maxFileSize: 4096),
      ));
      final current = await storage.read();
      final result = await storage.compareAndSwap(
        expectedRevision: current.revision,
        sourceText: '{"a":"deux"}',
      );
      expect(result.status, AisetCommitStatus.uncertain);
      expect(result.detail, allOf(contains(kRemoteResponseTooLarge), contains('do not repeat')));
      expect(result.detail, isNot(contains('ZZZ')),
          reason: 'the refused ACK body never reaches the caller');
      expect(result.revision, isNull, reason: 'no guessed revision');
      expect(hits['/document'], 2, reason: 'one read + one save, no third request');
    });

    test('the envelope consumer gets valid JSON text from the lazy decode, '
        'and the same response is still bounded by a budget', () async {
      final transport = createAisetHttpTransport(endpoint: endpoint);
      final response = await transport.send(
          RemoteRequest(method: 'GET', path: '/envelope', maxResponseBytes: 1 << 20));
      expect(response.transportCompleted, isTrue);
      // The transport handed back ONLY bytes; the text the
      // envelope codec needs is decoded on this very access.
      expect(response.bodyBytes, isNotNull);
      final answer = decodeEnvelope(response);
      expect(answer, isA<RemoteAnswerOk>());
      expect((answer as RemoteAnswerOk).data['exists'], isTrue);
      expect(answer.data['ok'], isTrue);
      expect(response.decodeJson(), isA<Map<String, Object?>>());
      // The same route with a budget inside the body is the
      // bounded failure: the text path is not exempt.
      final bounded = await transport.send(
          RemoteRequest(method: 'GET', path: '/envelope', maxResponseBytes: 8));
      expect(bounded.transportCompleted, isFalse);
      expect(bounded.transportFailure, kRemoteResponseTooLarge);
    });

    test('a mid-body stop leaves no half-read socket behind: the next '
        'request on the same transport instance still works', () async {
      final transport = createAisetHttpTransport(endpoint: endpoint);
      final breach = await transport.send(RemoteRequest(
          method: 'GET', path: '/chunked', maxResponseBytes: 4096));
      expect(breach.transportFailure, kRemoteResponseTooLarge);
      final next = await transport.send(
          RemoteRequest(method: 'GET', path: '/document', maxResponseBytes: 1 << 20));
      expect(next.transportCompleted, isTrue);
      expect(next.status, 200);
      expect(next.bodyBytes, equals(_servedDocument),
          reason: 'the connection was renewed, not reused desynced');
    });
  });
}

/// The length of the chunked fixture body: BOM + prefix + 40×4 KiB + suffix.
final int _chunkedBodyLength =
    utf8.encode(_chunkedPrefix).length + 40 * 4096 + _chunkedSuffix.length;

/// The chunked fixture's first segment, BOM included.
const String _chunkedPrefix = '\uFEFF{"a":"';

/// The bytes of [_chunkedPrefix], i.e. where its body text starts.
final List<int> _chunkedPrefixBytes = utf8.encode(_chunkedPrefix);

/// The chunked fixture's last segment.
const String _chunkedSuffix = '"}';

/// Answers one loopback request; see the group doc for why a
/// server-side write may fail here.
Future<void> _answer(HttpRequest request, String route) async {
  final response = request.response..bufferOutput = false;
  if (route.endsWith('/chunked')) {
    // NO declared length: the client can only bound this by
    // counting what arrives, so a mid-body check is what
    // must stop it.
    response.headers
      ..chunkedTransferEncoding = true
      ..contentType = ContentType.binary;
    response.add(utf8.encode(_chunkedPrefix));
    await response.flush();
    await Future<void>.delayed(const Duration(milliseconds: 2));
    // 40 separate 4 KiB chunks, one flush each.
    await response.addStream(
      Stream<List<int>>.fromIterable(
        List<List<int>>.generate(40, (_) => List<int>.filled(4096, 0x61)),
      ),
    );
    response.add(utf8.encode(_chunkedSuffix));
    await response.close();
  } else if (route.endsWith('/envelope')) {
    // The aiset_service answer shape, chunked: the consumer
    // needs TEXT, so the lazy decode is what must produce valid
    // JSON. Built from a real map so no quoting is hand-rolled.
    response.headers
      ..chunkedTransferEncoding = true
      ..contentType = ContentType.json;
    // One real envelope JSON, written in TWO chunks:
    // the body only comes together as it streams.
    final body = jsonEncode({
      'ok': true,
      'document': 'd',
      'exists': true,
      'pad': 'y' * 64,
    });
    final splitAt = body.indexOf('"exists"');
    response.add(utf8.encode(body.substring(0, splitAt)));
    await response.flush();
    response.add(utf8.encode(body.substring(splitAt)));
    await response.close();
  } else if (route.endsWith('/document')) {
    if (request.method == 'PUT') {
      await request.drain<void>();
      response.headers
        ..chunkedTransferEncoding = true
        ..set('etag', '"sha256:${'e' * 32}"');
      // A conditional-save ACK far larger than the profile's
      // budget: the client must stop INSIDE it.
      response.add(List<int>.filled(200000, _tailByte));
      await response.close();
    } else {
      response.headers
        ..chunkedTransferEncoding = false
        ..contentType = ContentType.binary
        ..contentLength = _servedDocument.length
        ..set('etag', '"${sourceRevisionOfBytes(_servedDocument)}"');
      response.add(_servedDocument);
      await response.close();
    }
  } else {
    response.statusCode = 404;
    await response.close();
  }
}

final class _RecordingTransport implements RemoteTransport {
  _RecordingTransport(this._reply);

  final RemoteResponse Function(RemoteRequest request) _reply;

  final List<RemoteRequest> requests = [];

  @override
  Future<RemoteResponse> send(RemoteRequest request) async {
    requests.add(request);
    return _reply(request);
  }
}
