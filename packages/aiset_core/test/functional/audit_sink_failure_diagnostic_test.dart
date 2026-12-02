/// Finding R-P1-03 (HIGH): `proposal_1.md` item 3 asks
/// for the audit failure to "report the audit failure via a
/// separate value-free diagnostic" and to "not send that diagnostic to the
/// failing sink again". The write-containment half shipped; the
/// diagnostic half was only a `TODO(audit-sink-diagnostic)`.
///
/// What is pinned here:
///
///  * the optional `onAuditSinkFailure` hook of `AisetService`: when
///    the sink throws on `operations`, the hook receives the
///    event NAME and the raw exception — and NOT the dropped
///    payload (the signature carries no map; and the
///    library hands over nothing of the record);
///  * the write still stands: `stored: true`, the committed bytes,
///    one subscriber notification — the hook cannot regress the item-3
///    containment;
///  * the hook is NOT the sink: the failing sink is never re-called with
///    the diagnostic, and the diagnostic never re-enters the audit
///    channel;
///  * a hook that ITSELF throws is swallowed outside the
///    sink's own `try` too, and still does not corrupt the caller's
///    write result;
///  * a hook is not invoked when the sink does not throw;
///  * the bootstrap's own `bootstrap` record reports through
///    `AisetBootstrap(onAuditSinkFailure: …)` the same way;
///  * the reported diagnostic is value-free from the
///    library's side: only `(eventName, exception)`, never a
///    pointer-bearing or value-bearing payload map.
///
/// Hermetic: memory storage, no fixture, no baseline, no Python.
library;

import 'package:aiset_core/aiset_core.dart';
import 'package:test/test.dart';

import '../test_utils/bootstrap_fixtures.dart';

/// The document id every case registers under.
const String diagDoc = 'cfg';

/// A descriptor of two live-applied ints.
const String diagDescriptor = '''
{ descriptor_version: "1.0", root: { type: "object",
    children: { a: { type: "int", apply: "live" },
                b: { type: "int", apply: "live" } } } }
''';

/// The stored bytes every case starts from.
const String diagSource = '{ a: 1, b: 1 }';

/// `set /a 2`, the write the committed cases submit.
const AisetOperation saveA =
    AisetOperation(kind: AisetOperationKind.set, path: '/a', valueText: '2');

/// Records what the diagnostic hook was given.
class _Diag {
  final List<(String, Object)> calls = [];

  void on(String event, Object error) => calls.add((event, error));
}

void main() {
  group('R-P1-03: onAuditSinkFailure reports a sink throw value-free', () {
    test('sink throws on `operations`: the hook gets the event name and the exception, '
        'the write still stands, the notification still goes out, and the diagnostic never '
        're-enters the sink', () async {
      final diag = _Diag();
      final sinkEvents = <String>[];
      final delivered = <ChangeEvent>[];
      var sinkAttempts = 0;
      final storage = AisetMemoryStorage(initialText: diagSource);
      final service = AisetService(
        audit: (name, payload) {
          sinkAttempts++;
          if (name == 'operations') {
            throw StateError('sink cannot record $name');
          }
          sinkEvents.add(name);
        },
        onAuditSinkFailure: diag.on,
      )..register(AisetDocumentRegistration(
          documentId: diagDoc, storage: storage, descriptorSource: diagDescriptor));
      service.subscribe(diagDoc, const ['/a', '/b'], delivered.add, principal: Principal.demo());

      final result = await service.applyOperations(
        diagDoc,
        const [saveA],
        expected: await service.revisionPair(diagDoc, principal: Principal.demo()),
        principal: Principal.demo(),
      );

      expect(result.stored, isTrue, reason: 'the containment stands: ${result.failure}');
      expect(storage.text, '{ a: 2, b: 1 }');
      expect(delivered, hasLength(1), reason: 'the notification is still delivered');

      // The diagnostic fired exactly once, with the event
      // NAME and the raw exception.
      expect(diag.calls, hasLength(1));
      expect(diag.calls.single.$1, 'operations');
      expect(diag.calls.single.$2, isA<StateError>(),
          reason: 'the hook gets the exception the sink threw');

      // The diagnostic was NOT routed back through the
      // sink: the sink attempted `operations` exactly ONCE (the throw),
      // and every name the sink ACCEPTED is a name other than the
      // refused record — nothing is re-delivered and no diagnostic
      // re-enters the failing channel.
      expect(sinkAttempts, 2,
          reason: 'the accepted `register` attempt plus the single '
              'refused `operations` attempt, and no retry');
      expect(sinkEvents, isNot(contains('operations')),
          reason: 'the refused record is not re-delivered and no diagnostic name '
              're-enters the failing channel');
    });

    test('the dropped payload never reaches the hook (value-free by signature and by value)',
        () async {
      // The `operations` record's payload names the
      // document, the operation paths and the principal id. The hook
      // receives only `(event, error)` — this test pins that
      // what the hook SEES carries none of the payload's
      // distinctive fields.
      final seen = <String>[];
      final service = AisetService(
        audit: (name, payload) {
          if (name == 'operations') throw StateError('nope');
        },
        onAuditSinkFailure: (event, error) => seen.add('$event|${error.runtimeType}'),
      )..register(AisetDocumentRegistration(
          documentId: diagDoc,
          storage: AisetMemoryStorage(initialText: diagSource),
          descriptorSource: diagDescriptor));

      await service.applyOperations(
        diagDoc,
        const [saveA],
        expected: await service.revisionPair(diagDoc, principal: Principal.demo()),
        principal: Principal.demo(),
      );

      expect(seen, ['operations|StateError']);
      expect(seen.join(), isNot(anyOf(contains(diagDoc), contains('/a'))),
          reason: 'the hook sees the event name and the error class only — '
              'a host keeping its message value-free keeps the whole diagnostic value-free');
    });

    test('a hook that ITSELF throws is swallowed too, and the write result stands',
        () async {
      final delivered = <ChangeEvent>[];
      final storage = AisetMemoryStorage(initialText: diagSource);
      final service = AisetService(
        audit: (name, payload) => throw StateError('sink always fails'),
        onAuditSinkFailure: (event, error) => throw ArgumentError('the diagnostic is broken too'),
      )..register(AisetDocumentRegistration(
          documentId: diagDoc, storage: storage, descriptorSource: diagDescriptor));
      service.subscribe(diagDoc, const ['/a', '/b'], delivered.add, principal: Principal.demo());

      final result = await service.applyOperations(
        diagDoc,
        const [saveA],
        expected: await service.revisionPair(diagDoc, principal: Principal.demo()),
        principal: Principal.demo(),
      );

      expect(result.stored, isTrue, reason: 'a broken diagnostic cannot un-commit the write');
      expect(storage.text, '{ a: 2, b: 1 }');
      expect(delivered, hasLength(1));
    });

    test('no hook fires when the sink accepts every record', () async {
      final diag = _Diag();
      final service = AisetService(
        audit: (name, payload) {},
        onAuditSinkFailure: diag.on,
      )..register(AisetDocumentRegistration(
          documentId: diagDoc,
          storage: AisetMemoryStorage(initialText: diagSource),
          descriptorSource: diagDescriptor));

      final result = await service.applyOperations(
        diagDoc,
        const [saveA],
        expected: await service.revisionPair(diagDoc, principal: Principal.demo()),
        principal: Principal.demo(),
      );

      expect(result.stored, isTrue);
      expect(diag.calls, isEmpty);
    });

    test('a refusal whose `rejected` record the sink refuses still returns the refusal '
        'and reports the sink failure once', () async {
      final diag = _Diag();
      final storage = AisetMemoryStorage(initialText: diagSource);
      final service = AisetService(
        audit: (name, payload) => throw StateError('sink refuses everything'),
        onAuditSinkFailure: diag.on,
      )..register(AisetDocumentRegistration(
          documentId: diagDoc, storage: storage, descriptorSource: diagDescriptor));

      final readOnly = Principal('ro', {AisetPermission.readEffective});
      final result = await service.applyOperations(
        diagDoc,
        const [saveA],
        expected: await service.revisionPair(diagDoc, principal: Principal.demo()),
        principal: readOnly,
      );

      expect(result.stored, isFalse);
      expect(result.failure?.code, AisetErrorCode.forbidden,
          reason: 'the audit boundary cannot rewrite a refusal');
      expect(storage.text, diagSource);
      expect(diag.calls.map((c) => c.$1), ['register', 'rejected'],
          reason: 'every refused record — the registration record included — reports once');
    });

    test('the bootstrap\'s own `bootstrap` record failure reports through the hook too',
        () async {
      final diag = _Diag();
      final result = await AisetBootstrap(
        source: AisetBootstrapSourceMemory(AisetMemoryStorage(initialText: kValidDocument)),
        documentId: diagDoc,
        principal: kBootstrapPrincipal,
        descriptorSource: kBootstrapDescriptor,
        audit: (name, payload) => throw StateError('sink refuses $name'),
        onAuditSinkFailure: diag.on,
      ).run();

      expect(result.outcome, AisetBootstrapOutcome.loaded);
      expect(result.failure, isNull);
      // `register` + `bootstrap` both go through the bootstrap-side or
      // service-side boundary; with a total-refusal sink EVERY emitted
      // record reports. What matters for R-P1-03 is that the bootstrap's
      // own record is among them.
      expect(diag.calls.map((c) => c.$1), contains('bootstrap'));
      expect(diag.calls.every((c) => c.$2 is StateError), isTrue);
    });
  });
}
