/// The bounded response-body buffer of the remote transport.
///
/// Kept free of `dart:io` on purpose: the native leaf
/// (`transport_io.dart`) hands it the `HttpClientResponse` stream and a
/// test can hand it any other chunk stream, so the memory ceiling is
/// checkable with no server, no socket and no timer.
///
/// The rule it implements is `proposal_1.md` item #4: the applicable
/// byte budget is enforced WHILE the body is read — including for a
/// response with no declared length — so a misconfigured backend
/// cannot make the client allocate the whole body first. Bytes are
/// accumulated ONCE into a single growable `Uint8List` (a plain
/// `List<int>` costs eight bytes per element on the VM, which is the
/// opposite of a memory ceiling); the exact accepted range is handed out at
/// the end and nothing decodes the body here.
library;

import 'dart:async';
import 'dart:typed_data';

/// The outcome of one bounded body read, see [BoundedBodyRead].
sealed class ResponseBody {
  const ResponseBody();
}

/// The body ended within the budget. [bytes] is the EXACT response body —
/// byte-for-byte, a leading UTF-8 BOM included (`SPEC.md` amendment 3: the
/// stored bytes ARE the document, and the `document_api` profile re-hashes
/// them against the server's `ETag`).
final class ResponseBodyOk extends ResponseBody {
  /// Wraps a completed within-budget body.
  const ResponseBodyOk(this.bytes);

  /// The whole body, as ONE buffer.
  final Uint8List bytes;
}

/// A chunk would have taken the buffer past the budget, so the read STOPPED:
/// the subscription is cancelled and no further byte is appended or
/// allocated. The transport reports this as a failed round trip named
/// `kRemoteResponseTooLarge`; it never invents an HTTP status, because a
/// WRITE whose acknowledgement was too large to read must stay in the
/// uncertain class of `SPEC.md` amendment 8.
final class ResponseBodyTooLarge extends ResponseBody {
  /// Wraps a breach verdict with the number of bytes that were
  /// accepted before it — a COUNT only, never content.
  const ResponseBodyTooLarge(this.acceptedBytes);

  /// How many bytes the buffer held when the budget tripped (`0` when a
  /// declared `Content-Length` was refused before the first chunk).
  final int acceptedBytes;
}

/// Pulls one response body into a single buffer that never grows past the
/// budget.
///
/// The subscription starts immediately. [future] completes with
/// [ResponseBodyOk] when the body ends, or with [ResponseBodyTooLarge] the
/// moment the budget trips. A stream error propagates so the caller classifies
/// it as it would any other transport error. A read abandoned by another
/// outcome (a lost timeout or cancellation race) still has to let go of the
/// socket, which is what [cancel] is for; the caller does it in a `finally`.
final class BoundedBodyRead {
  /// Reads [stream] with a ceiling of [maxResponseBytes] (`null` = no
  /// ceiling, the caller's deliberate opt-out).
  /// [declaredContentLength] is the response's declared `Content-Length`,
  /// or a non-positive value when the server declared none (chunked); a
  /// declaration over the budget is refused before a single chunk is pulled.
  BoundedBodyRead(
    Stream<List<int>> stream, {
    required int? maxResponseBytes,
    int? declaredContentLength,
  }) : _max = maxResponseBytes {
    if (_exceedsBudget(declaredContentLength ?? 0)) {
      _done = true;
      _result.complete(const ResponseBodyTooLarge(0));
      return;
    }
    _subscription = stream.listen(
      _onChunk,
      onDone: _onDone,
      onError: (Object error, StackTrace stack) {
        if (!_result.isCompleted) _result.completeError(error, stack);
      },
      cancelOnError: true,
    );
  }

  /// The byte ceiling, or `null` when the caller set none.
  final int? _max;

  /// The accumulation buffer; `null` while the body is still empty.
  Uint8List? _buffer;

  /// The number of accepted bytes, i.e. the used length of [_buffer].
  int _length = 0;

  var _done = false;
  StreamSubscription<List<int>>? _subscription;
  Future<void>? _releasing;
  final Completer<ResponseBody> _result = Completer<ResponseBody>();

  /// The result of the read; see the class doc.
  Future<ResponseBody> get future => _result.future;

  /// The bytes accepted SO FAR — a count only, so a test or a
  /// diagnostic can observe the stop without ever seeing content.
  int get acceptedBytes => _length;

  /// Lets go of the response stream, and waits for that release.
  /// Idempotent; safe to call after [future] completed, in which case
  /// it awaits the cancellation the read already started.
  Future<void> cancel() async {
    final subscription = _subscription;
    if (subscription != null) {
      _subscription = null;
      _releasing = subscription.cancel();
    }
    await _releasing;
  }

  /// Refuses the chunk BEFORE storing it when it would cross the budget, so
  /// the buffer never crosses the budget; otherwise
  /// appends it and keeps reading.
  void _onChunk(List<int> chunk) {
    if (_done) return;
    if (_exceedsBudget(chunk.length)) {
      _done = true;
      unawaited(cancel());
      _result.complete(ResponseBodyTooLarge(_length));
      return;
    }
    _append(chunk);
  }

  void _onDone() {
    if (_done) return;
    _done = true;
    unawaited(cancel());
    _result.complete(ResponseBodyOk(_exactBytes()));
  }

  /// Whether a further [incoming] bytes would take the buffer over its ceiling.
  bool _exceedsBudget(int incoming) {
    final max = _max;
    return max != null && _length + incoming > max;
  }

  /// Appends [chunk], growing the buffer geometrically but never past the
  /// budget. A chunk that would not fit was already refused by [_onChunk], so
  /// there is always room here.
  void _append(List<int> chunk) {
    if (chunk.isEmpty) return;
    final target = _buffer;
    final needed = _length + chunk.length;
    if (target == null || needed > target.length) {
      _buffer = Uint8List(_capacityFor(needed, _max))
        ..setRange(0, _length, target ?? Uint8List(0));
    }
    _buffer!.setRange(_length, needed, chunk);
    _length = needed;
  }

  /// The exact body: the buffer itself when it fit precisely, otherwise a
  /// VIEW over its used range. No second full copy is made — that is the point
  /// of accumulating once — and because [_capacityFor] clamps every
  /// allocation to the budget, the unused capacity a view keeps alive is
  /// itself never larger than the budget.
  Uint8List _exactBytes() {
    final buffer = _buffer;
    if (buffer == null) return Uint8List(0);
    if (buffer.length == _length) return buffer;
    return Uint8List.sublistView(buffer, 0, _length);
  }

  /// The buffer size to allocate for [needed] bytes: the next power of two
  /// from a 4 KiB floor, clamped to the budget so an over-budget
  /// body is never reserved, and never below [needed].
  static int _capacityFor(int needed, int? max) {
    const floor = 4096;
    var capacity = floor;
    while (capacity < needed) {
      capacity <<= 1;
    }
    if (max != null && capacity > max) capacity = max;
    if (capacity < needed) capacity = needed;
    return capacity;
  }
}
