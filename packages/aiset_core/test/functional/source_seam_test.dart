/// The string-based source seam (phase **P1**, `spec_aiset_extensions.md`
/// A-P1, design recorded in `proposal_aiset_flutter_update1.md` "P1 design").
///
/// `editSource` and `validateSource` let a host that owns persistence
/// validate and edit a JSON5 source it holds as TEXT — descriptor text, source
/// text, operations, principal — with no storage and no registration. The seam
/// is a THIN entry into the existing candidate engine, so the one
/// property that makes it safe to ship is that it cannot drift from that engine:
/// group T-A re-runs every interesting batch through
/// `AisetService.applyOperations(dryRun: true)` and compares. The two properties
/// that define the seam itself are pinned by T-B (nothing on the path
/// is storage) and T-C (nothing on the path is a
/// registration or a service).
///
/// Deliberate differences from the registered path are pinned, not hidden:
/// the seam reports UN-PROJECTED candidate text (T-A's last case) and it
/// surfaces a comment-preservation refusal as `preservationConflict`, which is
/// exactly what the service folds into a `COMMENT_PRESERVATION_CONFLICT` failure.
///
/// Hermetic: no fixture file, no Python clone, no `AISET_PYTHON_BASELINE`.
library;

import 'package:aiset_core/aiset_core.dart';
import 'package:test/test.dart';

/// One descriptor covering every shape the seam must agree about: an ordinary
/// writable key, a `read_only` key, a `const` key, an object whose replacement
/// would drop a comment, a container a batch can create and then fill, an
/// `int` with a maximum, and a secret key.
const String seamDescriptor =
    '{ descriptor_version: "1.0", project: "p",'
    ' config_version: "1", root: { type: "object", children: {'
    '   name: { type: "string" },'
    '   ro: { type: "string", read_only: true },'
    '   fixed: { type: "string", const: "nope" },'
    '   port: { type: "int", maximum: 10 },'
    '   tok: { type: "string", secret: true },'
    '   fresh: { type: "object", children: { deep: { type: "string" } } },'
    '   box: { type: "object", children: {'
    '     keep: { type: "int" }, other: { type: "int" } } } } } }';

/// The source every case starts from. `box.keep` carries a comment so a
/// replacement that drops it is a real preservation conflict, and `tok` is
/// the secret the seam must NOT redact.
const String seamSource =
    '{ name: "n", ro: "r", fixed: "nope", port: 1,'
    ' tok: "s3cr3t",'
    ' box: { keep: 1 /* mine */, other: 2 } }';

/// The comparable summary of one run.
///
/// The registered path and the seam report the same engine result
/// through two shapes, so this reduces each to the triple a
/// host actually branches on: the candidate text, the ordered issue
/// `rule@path` list, and the refusal code. A `null` [refusalCode] means the run
/// produced a usable candidate (or reported issues without refusing).
class _Outcome {
  const _Outcome(this.candidateText, this.rules, this.refusalCode);

  final String? candidateText;
  final List<String> rules;
  final String? refusalCode;

  @override
  String toString() =>
      'candidate=${_quote(candidateText)} rules=$rules refusal=$refusalCode';

  static String _quote(String? text) => text == null ? 'null' : '\'$text\'';
}

/// The batch one case stages.
class _Batch {
  const _Batch(this.label, this.operations, {this.principal});

  final String label;
  final List<AisetOperation> operations;

  /// The actor the batch runs as; the acting default is [Principal.demo].
  final Principal? principal;

  Principal get actor => principal ?? Principal.demo();
}

AisetOperation _set(String path, String valueText) => AisetOperation(
  kind: AisetOperationKind.set,
  path: path,
  valueText: valueText,
);

/// The registered dry run's summary for [batch].
Future<_Outcome> _viaRegisteredService(_Batch batch) async {
  final service = AisetService()
    ..register(
      AisetDocumentRegistration(
        documentId: 'cfg',
        storage: AisetMemoryStorage(initialText: seamSource),
        descriptorSource: seamDescriptor,
      ),
    );
  final pair = (await service.load('cfg', principal: batch.actor)).revisionPair;
  final result = await service.applyOperations(
    'cfg',
    batch.operations,
    expected: pair,
    principal: batch.actor,
    dryRun: true,
  );
  return _Outcome(result.candidateText, [
    for (final issue in result.issues) '${issue.rule}@${issue.path}',
  ], result.failure?.code);
}

/// The seam's summary for [batch], with the one documented fold spelled out: a
/// `preservationConflict` is the seam's structural report of the refusal the
/// service folds into `COMMENT_PRESERVATION_CONFLICT`.
_Outcome _viaSeam(_Batch batch) {
  final outcome = editSource(
    descriptorSource: seamDescriptor,
    source: seamSource,
    operations: batch.operations,
    principal: batch.actor,
  );
  return _Outcome(
    outcome.candidateText,
    [for (final issue in outcome.issues.items) '${issue.rule}@${issue.path}'],
    outcome.failure?.code ??
        (outcome.hasPreservationConflict
            ? AisetErrorCode.commentPreservationConflict
            : null),
  );
}

void main() {
  // ---------------------------------------------------------------------
  // T-A: the seam is the engine. Every case is a shape the pipeline
  // answers differently, and each pair is asserted equal on all
  // three members. This is the P1 anti-drift acceptance criterion.
  // ---------------------------------------------------------------------
  group('T-A: editSource agrees with the registered dry run', () {
    final batches = <_Batch>[
      _Batch('a valid set stores a candidate', [_set('/name', '"z"')]),
      _Batch('a later operation sees the earlier one', [
        _set('/fresh', '{ deep: "a" }'),
        _set('/fresh/deep', '"b"'),
      ]),
      _Batch('a changed read_only value is FORBIDDEN', [
        _set('/ro', '"changed"'),
      ]),
      _Batch('a changed const value is FORBIDDEN', [_set('/fixed', '"other"')]),
      _Batch('a re-spelled const value is FORBIDDEN too (C7f bytes)', [
        _set('/fixed', "'nope'"),
      ]),
      _Batch('an out-of-range int reports issues and keeps the candidate', [
        _set('/port', '999'),
      ]),
      _Batch('an undeclared path is one operation issue', [_set('/nope', '1')]),
      _Batch('a splice that would drop a comment is refused', [
        _set('/box', '{ other: 9 }'),
      ]),
      _Batch(
        'a secret write without the edit right is refused',
        [_set('/tok', '"taken"')],
        principal: Principal('nosec', {
          AisetPermission.readSource,
          AisetPermission.readEffective,
          AisetPermission.validate,
          AisetPermission.write,
        }),
      ),
    ];

    for (final batch in batches) {
      test(batch.label, () async {
        final registered = await _viaRegisteredService(batch);
        final seam = _viaSeam(batch);
        expect(
          seam.candidateText,
          equals(registered.candidateText),
          reason:
              '${batch.label}: the seam must produce the engine\'s '
              'candidate text, got $seam vs $registered',
        );
        expect(
          seam.rules,
          equals(registered.rules),
          reason:
              '${batch.label}: the seam must report the engine\'s issue '
              'set in order, got ${seam.rules} vs ${registered.rules}',
        );
        expect(
          seam.refusalCode,
          equals(registered.refusalCode),
          reason:
              '${batch.label}: the seam must refuse exactly what the '
              'pipeline refuses, got $seam vs $registered',
        );
      });
    }

    test('the preservation refusal is reported structurally by the seam', () {
      // The one place the two shapes differ on purpose, pinned rather than
      // smoothed over: `applyOperations` answers a comment-losing candidate
      // with a `COMMENT_PRESERVATION_CONFLICT` failure, while the
      // engine outcome — which is what `editSource` returns unchanged —
      // names the POINTER. Both mean "refused, nothing to keep";
      // a host reads the pointer from the seam and must not assume the
      // service's folded code is present here.
      final seam = editSource(
        descriptorSource: seamDescriptor,
        source: seamSource,
        operations: [_set('/box', '{ other: 9 }')],
        principal: Principal.demo(),
      );
      expect(
        seam.candidateText,
        isNull,
        reason: 'a refused candidate is reported as none',
      );
      expect(
        seam.vetoedOperation,
        isNull,
        reason: 'this is not an operation refusal',
      );
      expect(
        seam.preservationConflict,
        equals('/box'),
        reason: 'the seam hands back the engine\'s own pointer report',
      );
      expect(seam.hasPreservationConflict, isTrue);
    });

    test(
      'the seam reports the UN-PROJECTED candidate, unlike a dry run',
      () async {
        // The documented A-P1 limit, pinned so it cannot be
        // "fixed" silently: a principal that may not read secrets
        // gets the secret REMOVED from a registered dry run's
        // candidate (`_candidateForPrincipal`, SEC-01), while the
        // seam returns the engine's real bytes. The seam is a host-side
        // primitive, not a client view: a host that shows this text to a
        // client must project it first.
        final batch = _Batch(
          'un-projected',
          [_set('/name', '"z"')],
          principal: Principal(
            'n',
            AisetPermission.all.difference({AisetPermission.readSecret}),
          ),
        );
        final registered = await _viaRegisteredService(batch);
        final seam = _viaSeam(batch);
        expect(registered.candidateText, isNotNull);
        expect(
          registered.candidateText,
          isNot(contains('s3cr3t')),
          reason:
              'the registered view IS projected, which is the'
              ' difference this pin exists to record',
        );
        expect(
          seam.candidateText,
          contains('s3cr3t'),
          reason:
              'the seam does not redact: it returns what the engine'
              ' produced so the host can persist exactly what it asked for',
        );
      },
    );
  });

  // ---------------------------------------------------------------------
  // T-B: nothing on the seam path is storage.
  // ---------------------------------------------------------------------
  group('T-B: the seam path reaches no storage', () {
    test('a successful edit reports no storage refusal', () {
      // The seam's registration carries a private adapter whose every read and
      // write throws `UNSUPPORTED_CAPABILITY` naming the seam, so a
      // green run IS the proof of non-reach: if the pipeline ever consulted
      // `registration.storage` on this path, the refusal would surface here as
      // a failure instead of a candidate. Asserted positively (a real
      // candidate) and negatively (no storage code, no seam refusal text).
      final outcome = editSource(
        descriptorSource: seamDescriptor,
        source: seamSource,
        operations: [_set('/name', '"z"')],
        principal: Principal.demo(),
      );
      expect(
        outcome.candidateText,
        equals(
          '{ name: "z", ro: "r",'
          ' fixed: "nope", port: 1, tok: "s3cr3t",'
          ' box: { keep: 1 /* mine */, other: 2 } }',
        ),
      );
      expect(outcome.hasErrors, isFalse);
      expect(
        outcome.failure?.code,
        isNot(equals(AisetErrorCode.unsupportedCapability)),
        reason:
            'a storage adapter was reached: the seam must never read or '
            'write a stored document',
      );
      expect(
        [for (final issue in outcome.issues.items) issue.message].join('\n'),
        isNot(contains('source seam')),
        reason:
            'the adapter refusal message must never appear on a '
            'healthy seam path',
      );
    });

    test('a validation run reports no storage refusal either', () {
      final issues = validateSource(
        descriptorSource: seamDescriptor,
        source:
            '{ name: "n", ro: "r", fixed: "nope", port: 9,'
            ' tok: "s3cr3t", box: { keep: 1, other: 2 } }',
        principal: Principal.demo(),
      );
      expect(
        issues.items,
        isEmpty,
        reason:
            'the source is valid, so the '
            'walk must be silent rather than blocked by a storage error',
      );
      expect(
        [for (final issue in issues.items) issue.message].join('\n'),
        isNot(contains('source seam')),
      );
    });

    test('an unparseable source to validateSource is a parse issue, never a '
        'throw', () {
      // The whole reason `validateSource` exists beside `editSource`: a host
      // editing a live buffer must be able to display "not valid yet"
      // without catching a library exception. Mirrors the shape
      // `AisetService.validateDocumentSource` uses for an external candidate.
      final issues = validateSource(
        descriptorSource: seamDescriptor,
        source: '{ name: 1 ro: "r" }',
        principal: Principal.demo(),
      );
      final rules = [for (final issue in issues.items) issue.rule];
      expect(
        rules,
        equals(['parse']),
        reason: 'exactly one `parse` issue: observed ${issues.items}',
      );
      expect(
        issues.hasErrors,
        isTrue,
        reason: 'a parse refusal blocks: a host must not offer Save',
      );
      expect(
        issues.items.single.path,
        isEmpty,
        reason: 'the refusal is about the whole text, not one pointer',
      );
      expect(
        issues.items.single.message,
        contains('Expected \',\''),
        reason: 'and it carries the parser\'s own reason, unchanged',
      );
    });

    test(
      'a valid source to validateSource reports the descriptor\'s issues',
      () {
        // The same walk the pipeline runs, so a
        // seam-side validation cannot be more permissive than a registered one.
        final issues = validateSource(
          descriptorSource: seamDescriptor,
          source:
              '{ name: 1, ro: "r", fixed: "nope", port: 1,'
              ' tok: "s", box: { keep: 1, other: 2 } }',
          principal: Principal.demo(),
        );
        expect(
          [for (final issue in issues.items) '${issue.rule}@${issue.path}'],
          equals(['type@/name']),
          reason:
              'the `int`-vs-`string` contradiction is found with no '
              'registration and no storage',
        );
        expect(issues.hasErrors, isTrue);
      },
    );
  });

  // ---------------------------------------------------------------------
  // T-C: the seam needs no service and no registration.
  // ---------------------------------------------------------------------
  group('T-C: the seam works with nothing registered', () {
    test('no AisetService and no register call is required', () {
      // The A-P1 host: it holds three strings and an actor. There is no
      // `AisetService` in this test at all, so neither `_states`,
      // `_reload`, `registrationOf` nor any revision bookkeeping is on the path:
      // the seam could not compile against them from here.
      final outcome = editSource(
        descriptorSource: seamDescriptor,
        source: seamSource,
        operations: [_set('/name', '"from text only"')],
        principal: Principal.demo(),
      );
      expect(outcome.failure, isNull);
      expect(outcome.candidateText, contains('from text only'));
      expect(outcome.hasErrors, isFalse);

      final issues = validateSource(
        descriptorSource: seamDescriptor,
        source:
            '{ name: "ok", ro: "r", fixed: "nope", port: 2,'
            ' tok: "s", box: { keep: 1, other: 2 } }',
        principal: Principal.demo(),
      );
      expect(
        issues.hasErrors,
        isFalse,
        reason:
            'an unregistered, storage-free validation still sees the '
            'descriptor: ${issues.items}',
      );
    });

    test('an edit with no operations is the identity, not a refusal', () {
      // The seam inherits `buildCandidate`'s contract: an empty batch
      // describes no change, so the source comes back unchanged. The
      // registered path answers `BAD_REQUEST` to the same call because it
      // checks the batch BEFORE the engine — an input rule, not a candidate
      // rule. Pinned so the difference is a decision on record rather than an
      // accident of delegation.
      final outcome = editSource(
        descriptorSource: seamDescriptor,
        source: seamSource,
        operations: const [],
        principal: Principal.demo(),
      );
      expect(outcome.failure, isNull);
      expect(
        outcome.candidateText,
        equals(seamSource),
        reason: 'zero operations must edit nothing',
      );
      expect(outcome.issues.items, isEmpty);
    });

    test('the seam enforces the write path\'s up-front validate gate', () {
      // `applyOperations` requires `validate` for a dry run and `write` for a
      // real one; the seam never stores, so it requires `validate` and says
      // so in the same shape — an `AisetFailure` value on the outcome,
      // not an exception, and no candidate.
      final outcome = editSource(
        descriptorSource: seamDescriptor,
        source: seamSource,
        operations: [_set('/name', '"z"')],
        principal: Principal.none('anon'),
      );
      expect(
        outcome.failure?.code,
        equals(AisetErrorCode.forbidden),
        reason: 'a caller who may not validate may not edit either',
      );
      expect(
        outcome.failure?.message,
        contains(AisetPermission.validate),
        reason: 'and the refusal names the permission it wanted',
      );
      expect(
        outcome.candidateText,
        isNull,
        reason: 'a denied actor gets no engine output at all',
      );

      // The sibling half: a caller who MAY validate is not stopped by
      // the absence of the read-secret right (that only changes the
      // projection, which the seam does not perform).
      final allowed = editSource(
        descriptorSource: seamDescriptor,
        source: seamSource,
        operations: [_set('/name', '"z"')],
        principal: Principal('v', {AisetPermission.validate}),
      );
      expect(allowed.failure, isNull);
      expect(allowed.candidateText, contains('"z"'));
    });

    test('validateSource throws the same gate as a denial', () {
      // `validateDocumentSource` uses `_require`, which THROWS; the seam
      // mirrors that method, so it throws rather than returning a quiet
      // empty list. The asymmetry with `editSource` (which reports a
      // `failure`, mirroring `applyOperations`) is deliberate and pinned here.
      expect(
        () => validateSource(
          descriptorSource: seamDescriptor,
          source: seamSource,
          principal: Principal.none('anon'),
        ),
        throwsA(
          isA<AisetFailure>()
              .having((f) => f.code, 'code', AisetErrorCode.forbidden)
              .having(
                (f) => f.message,
                'message',
                contains(AisetPermission.validate),
              ),
        ),
        reason: 'a denied validation must not look like a clean source',
      );
    });

    test(
      'a seam call cannot disturb a document a service happens to hold',
      () async {
        // The observable half of "no storage on the seam path". The seam
        // addresses nothing, but a host naturally reuses its real document id
        // as the message label, so this pins the two things a
        // write-through seam would break: the stored bytes stay exactly as
        // the service registered them, and the seam's own candidate
        // still reports the refusal that keeps it inert.
        const documentId = 'cfg';
        final service = AisetService()
          ..register(
            AisetDocumentRegistration(
              documentId: documentId,
              storage: AisetMemoryStorage(initialText: seamSource),
              descriptorSource: seamDescriptor,
            ),
          );
        final before = (await service.load(
          documentId,
          principal: Principal.demo(),
        )).sourceText;

        final seam = editSource(
          descriptorSource: seamDescriptor,
          source: seamSource,
          operations: [_set('/name', '"seam only"')],
          principal: Principal.demo(),
          documentId: documentId,
        );
        expect(
          seam.candidateText,
          contains('seam only'),
          reason: 'the seam produced its candidate in memory',
        );

        final after = (await service.load(
          documentId,
          principal: Principal.demo(),
        )).sourceText;
        expect(
          after,
          equals(before),
          reason:
              'a seam call must not write through to a registered '
              'document of the same id',
        );
        expect(after, equals(seamSource));
      },
    );
  });

  // ---------------------------------------------------------------------
  // T-D: every composition parameter the seam accepts must
  // actually reach the engine. T-A passes only defaults, so a dropped
  // argument would be invisible there; each case here asserts a
  // MEASURED flip: the answer with the parameter differs from the answer
  // without it, in the direction the parameter documents.
  // ---------------------------------------------------------------------
  group('T-D: the seam threads every composition input', () {
    test('layers fills a required gap the source does not have', () {
      const descriptor =
          '{ descriptor_version: "1.0", project: "p",'
          ' config_version: "1", root: { type: "object", children: {'
          '   name: { type: "string", required: true } } } }';
      expect(
        seamRules(
          validateSource(
            descriptorSource: descriptor,
            source: '{}',
            principal: Principal.demo(),
          ).items,
        ),
        equals(['required@/name']),
        reason: 'control: the required child is absent',
      );
      expect(
        seamRules(
          validateSource(
            descriptorSource: descriptor,
            source: '{}',
            principal: Principal.demo(),
            layers: const [
              MountLayer(owner: 'p', target: '/name', source: '"filled"'),
            ],
          ).items,
        ),
        isEmpty,
        reason:
            'the MountLayer supplies /name, so the same text validates:'
            ' `layers` reached applyMountLayers',
      );
    });

    test('typedefSources compile a node whose type is a typedef', () {
      const descriptor =
          '{ descriptor_version: "1.0", project: "p",'
          ' config_version: "1", root: { type: "object", children: {'
          '   w: { type: "worker" } } } }';
      const typedef =
          '{ descriptor_version: "1.0", root: { type: "object",'
          ' children: { declared: { typedef: "worker", type: "int" } } } }';
      // Without the typedef source the descriptor does not even
      // compile, so a dropped argument cannot pass silently.
      expect(
        () => validateSource(
          descriptorSource: descriptor,
          source: '{ w: 1 }',
          principal: Principal.demo(),
        ),
        throwsA(
          isA<DescriptorException>().having(
            (e) => e.code,
            'code',
            AisetErrorCode.invalidDescriptor,
          ),
        ),
        reason: 'an unresolved typedef is INVALID_DESCRIPTOR',
      );
      expect(
        seamRules(
          validateSource(
            descriptorSource: descriptor,
            source: '{ w: 1 }',
            principal: Principal.demo(),
            typedefSources: const [typedef],
          ).items,
        ),
        isEmpty,
        reason: 'with typedefSources the same node compiles and validates',
      );
    });

    test('fragments mount a child that then governs validation', () {
      const descriptor =
          '{ descriptor_version: "1.0", project: "p",'
          ' config_version: "1", root: { type: "object", children: {'
          '   a: { type: "string" } } } }';
      const fragment =
          '{ descriptor_version: "1.0", root: { type: "object",'
          ' children: { extra: { type: "int" } } } }';
      const source = '{ a: "ok", extra: 1 }';
      expect(
        seamRules(
          validateSource(
            descriptorSource: descriptor,
            source: source,
            principal: Principal.demo(),
          ).items,
        ),
        equals(['undeclared_field@/extra']),
        reason: 'control: without the fragment the key is undeclared',
      );
      expect(
        seamRules(
          validateSource(
            descriptorSource: descriptor,
            source: source,
            principal: Principal.demo(),
            fragments: const [
              DescriptorFragment(
                source: fragment,
                mount: '/root/children/extra',
              ),
            ],
          ).items,
        ),
        equals(['type@/extra']),
        reason:
            'the mounted fragment makes /extra a DECLARED, governed'
            ' position, so the rule changes from'
            ' `undeclared_field` to `type`: the fragment reached the walk',
      );
    });

    test('a custom resolver changes validity', () {
      const descriptor =
          '{ descriptor_version: "1.0", project: "p",'
          ' config_version: "1", root: { type: "object", children: {'
          '   port: { type: "int", env: { allowed: true, convert: "int" } } } } }';
      const source = '{ port: \${APP_PORT} }';
      expect(
        seamRules(
          validateSource(
            descriptorSource: descriptor,
            source: source,
            principal: Principal.demo(),
          ).items,
        ),
        equals(['env_conversion@/port']),
        reason: 'control: with no override the placeholder cannot convert',
      );
      expect(
        seamRules(
          validateSource(
            descriptorSource: descriptor,
            source: source,
            principal: Principal.demo(),
            resolver: const Resolver(overrides: {'APP_PORT': '8080'}),
          ).items,
        ),
        isEmpty,
        reason: 'the caller Resolver supplies a convertible value',
      );
    });

    test('caller limits are used, not the default profile', () {
      const descriptor =
          '{ descriptor_version: "1.0", project: "p",'
          ' config_version: "1", root: { type: "object", children: {'
          '   n: { type: "string" } } } }';
      const source = '{ n: "0123456789" }';
      expect(
        seamRules(
          validateSource(
            descriptorSource: descriptor,
            source: source,
            principal: Principal.demo(),
          ).items,
        ),
        isEmpty,
        reason: 'control: the default profile allows ten runes',
      );
      expect(
        seamRules(
          validateSource(
            descriptorSource: descriptor,
            source: source,
            principal: Principal.demo(),
            limits: const Limits(maxStringLength: 8),
          ).items,
        ),
        equals(['max_string_length@/n']),
        reason: 'validateSource applies the CALLER limits',
      );
      // The edit half threads limits too.
      final edited = editSource(
        descriptorSource: descriptor,
        source: source,
        operations: const [],
        principal: Principal.demo(),
        limits: const Limits(maxStringLength: 8),
      );
      expect(
        seamRules(edited.issues.items),
        equals(['max_string_length@/n']),
        reason: 'editSource passes limits into buildCandidate',
      );
    });

    test('documentId labels a parse failure and nothing else', () {
      const descriptor =
          '{ descriptor_version: "1.0", project: "p",'
          ' config_version: "1", root: { type: "object", children: {'
          '   n: { type: "string" } } } }';
      Json5ParseException? thrown;
      try {
        editSource(
          descriptorSource: descriptor,
          source: '{ n: }',
          operations: const [],
          principal: Principal.demo(),
          documentId: 'my-custom-doc-id',
        );
      } on Json5ParseException catch (error) {
        thrown = error;
      }
      expect(thrown, isNotNull, reason: 'editSource throws on a bad source');
      expect(
        thrown!.toString(),
        contains('my-custom-doc-id'),
        reason: 'the origin label threads into the parse failure',
      );
      final issues = validateSource(
        descriptorSource: descriptor,
        source: '{ n: }',
        principal: Principal.demo(),
        documentId: 'my-custom-doc-id',
      );
      expect(
        seamRules(issues.items),
        equals(['parse@']),
        reason: 'validateSource folds the same refusal into a parse issue',
      );
      expect(
        issues.items.single.message,
        isNot(contains('my-custom-doc-id')),
        reason:
            'and the documented limit holds: no issue MESSAGE carries the'
            ' origin, only the exception toString does',
      );
    });
  });

  // ---------------------------------------------------------------------
  // T-E: the two contract asymmetries the seam documents, pinned so a
  // later "cleanup" cannot quietly unify or invert them.
  // ---------------------------------------------------------------------
  group('T-E: the parse shape and the documented validate asymmetry', () {
    test('editSource throws on an unparseable base source', () {
      // The deliberate opposite of validateSource: editSource
      // delegates to `buildCandidate`, which parses the base text outside any
      // refusal, so a source that cannot be READ propagates
      // `Json5ParseException` instead of becoming a `parse` issue. A
      // host that wants the issue shape calls validateSource.
      expect(
        () => editSource(
          descriptorSource: seamDescriptor,
          source: '{ a: }',
          operations: const [],
          principal: Principal.demo(),
        ),
        throwsA(isA<Json5ParseException>()),
        reason:
            'an unreadable base source must propagate: the two entries'
            ' differ here on purpose',
      );
    });

    test('validateSource agrees with the registered validate method', () async {
      // The anti-drift guard for the VALIDATE half (T-A guards the EDIT
      // half), on the text that also separates the two seam entries.
      final seam = validateSource(
        descriptorSource: rpaDescriptor,
        source: rpaSource,
        principal: Principal.demo(),
        limits: rpaLimits,
      );
      final service = AisetService(limits: rpaLimits)
        ..register(
          AisetDocumentRegistration(
            documentId: 'cfg',
            storage: AisetMemoryStorage(initialText: rpaSource),
            descriptorSource: rpaDescriptor,
          ),
        );
      final registered = await service.validateDocumentSource(
        'cfg',
        rpaSource,
        principal: Principal.demo(),
      );
      expect(
        seamShape(seam.items),
        equals(seamShape(registered.issues)),
        reason:
            'the seam must be the registered validate walk,'
            ' rule/path/severity for rule/path/severity',
      );
      expect(
        seamShape(seam.items),
        isNotEmpty,
        reason: 'agreeing on two empty lists would prove nothing',
      );
    });

    test(
      'the two seam entries disagree exactly where the doc says they may',
      () {
        // The measured asymmetry behind the validateSource dartdoc:
        // `buildCandidate` runs a PRE-RESOLUTION `checkLimits` over the STORED
        // tree and short-circuits on a hit, while `_resolveAndValidate`
        // resolves first and returns the resolution error before the
        // constraint walk. Both answers are correct for their own entry,
        // which is why neither side is "fixed" here.
        final edited = editSource(
          descriptorSource: rpaDescriptor,
          source: rpaSource,
          operations: const [],
          principal: Principal.demo(),
          limits: rpaLimits,
        );
        final validated = validateSource(
          descriptorSource: rpaDescriptor,
          source: rpaSource,
          principal: Principal.demo(),
          limits: rpaLimits,
        );
        expect(
          seamShape(edited.issues.items),
          equals(['max_string_length@/n:AisetSeverity.error']),
          reason: 'editSource reports the stored-tree limit first',
        );
        expect(
          seamShape(validated.items),
          equals(['env_not_allowed@/e:AisetSeverity.error']),
          reason: 'validateSource reports the resolution error',
        );
        expect(
          seamShape(validated.items),
          isNot(equals(seamShape(edited.issues.items))),
          reason:
              'the documented asymmetry, not an accident: if these ever'
              ' agree, update the dartdoc rather than delete this pin',
        );
      },
    );
  });
}

/// The descriptor, source and limits that separate the
/// pre-resolution STORED-tree limit rung from the resolution
/// stage: `e` may not resolve (a resolution error exists) and
/// `n` holds a string over the caller's `maxStringLength` (a
/// stored-tree breach exists). Both entries must find
/// SOMETHING — they just find different rules.
const String rpaDescriptor =
    '{ descriptor_version: "1.0", project: "p",'
    ' config_version: "1", root: { type: "object", children: {'
    '   e: { type: "string", env: { allowed: false } },'
    '   n: { type: "string" } } } }';
const String rpaSource = '{ e: \${APP_X}, n: "0123456789" }';
const Limits rpaLimits = Limits(maxStringLength: 8);

/// `rule@path` for each issue: the identity a host branches on.
List<String> seamRules(Iterable<AisetIssue> issues) => [
  for (final i in issues) '${i.rule}@${i.path}',
];

/// `rule@path:severity`, for a comparison that must not
/// ignore how loudly a rule fired.
List<String> seamShape(Iterable<AisetIssue> issues) => [
  for (final i in issues) '${i.rule}@${i.path}:${i.severity}',
];
