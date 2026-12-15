import 'dart:convert';

import 'package:aiset_core/aiset_core.dart';
import 'package:test/test.dart';

import 'corpus_expectations.dart';
import 'fixtures_io.dart';

/// Runs one corpus query against [document].
Object? runCorpusQuery(Json5Document document, String op, String pointer) {
  switch (op) {
    case 'stored_value':
      return document.storedValue(document.find(pointer));
    case 'value_text':
      return document.sliceOf(document.find(pointer)!);
    case 'format_of':
      return document.formatOf(document.find(pointer)!);
    case 'paths':
      return document.paths(pointer);
    default:
      throw StateError('unknown corpus query op: $op');
  }
}

/// Applies the corpus operation [operation] to [document] and returns the
/// produced source text.
String applyCorpusOperation(
    Json5Document document, Map<String, Object?> operation) {
  switch (operation['op']! as String) {
    case 'set':
      return document.applySet(
          operation['pointer']! as String, operation['value_text']! as String);
    case 'add':
      return document.applyAdd(
          operation['pointer']! as String, operation['value_text']! as String);
    case 'remove':
      return document.applyRemove(operation['pointer']! as String);
    case 'move':
      return document.applyMove(
          operation['source']! as String, operation['target']! as String);
    case 'rename':
      return document.applyRename(
          operation['pointer']! as String, operation['new_key']! as String);
    default:
      throw StateError('unknown corpus operation: $operation');
  }
}

// -- the getTree / doctor corpus replay -----------------------------------

/// A content-addressed `sha256:...` token is stripped (set null) at
/// any depth by `tool/python/corpus_driver.py`; the replay does the
/// same to the Dart payload so the two are comparable
/// (the design A4/B6 determinism rule).
Object? _stripTokens(Object? value) {
  if (value is Map) {
    return <String, Object?>{
      for (final entry in value.entries)
        entry.key as String: _stripTokens(entry.value),
    };
  }
  if (value is List) return <Object?>[for (final item in value) _stripTokens(item)];
  if (value is String && value.startsWith('sha256:')) return null;
  return value;
}

String _renderTreeText(Object? value) {
  if (value == null) return 'null';
  if (value is bool) return value ? 'true' : 'false';
  if (value is num) {
    // A whole number renders without a fractional
    // tail, matching the Python driver and the
    // effective value's storage as int.
    return value == value.round() ? value.toInt().toString() : '$value';
  }
  return '$value';
}

Object? _flatField(Object? field) {
  if (field is! Map) return field;
  const nested = {
    'children',
    'children_options',
    'additional_children',
    'description_localized',
    'title_localized',
  };
  return <String, Object?>{
    for (final entry in field.entries)
      if (!nested.contains(entry.key)) entry.key as String: _stripTokens(entry.value),
  };
}

const List<String> _leafKinds = ['leaf', 'array_item', 'undeclared'];

/// Rebuilds the driver's contract projection from a
/// Dart [node], walking it in the same pre-order and emitting the
/// same per-row members. [capabilityPins] maps a path to the
/// capability members the case asserts there (read from the stored
/// baseline rows, so the projection asks the same
/// questions the baseline answered).
List<Map<String, Object?>> treeDartProjection(
    AisetTreeNode node, String view, Map<String, List<String>> capabilityPins) {
  final rows = <Map<String, Object?>>[];
  void walk(AisetTreeNode n) {
    final kind = n.kind.label;
    final denied = n.accessDenied;
    final row = <String, Object?>{
      'path': n.path,
      'exists': n.exists,
      'accessDenied': denied,
      'kind': kind,
      'type': n.type,
      'apply': n.apply,
    };
    final wanted = capabilityPins[n.path];
    if (wanted != null) {
      final caps = n.capabilities.toMap();
      row['capabilities'] = <String, Object?>{for (final m in wanted) m: caps[m]};
    }
    if (_leafKinds.contains(kind)) {
      // Mirrors the driver: in the SOURCE view the row carries the raw
      // value_text (null when absent or denied — a denied
      // fragment reports no text); in the EFFECTIVE view
      // the leaf's value is rendered as text, so an
      // explicit null becomes the text `null` while an absent
      // position has no text at all (SPEC.md amendment 2 keeps
      // absent and null distinct).
      final exists = n.exists;
      row['viewText'] = !exists
          ? null
          : (view == 'source' ? n.valueText : _renderTreeText(n.effectiveText));
    }
    if (_leafKinds.contains(kind) || denied) {
      row['field'] = _flatField(n.field);
    }
    final children = n.children;
    if (children != null && children.isNotEmpty) {
      row['childPaths'] = [for (final c in children) c.path];
    }
    final items = n.items;
    if (items != null && items.isNotEmpty) {
      row['itemPaths'] = [for (final i in items) i.path];
    }
    rows.add(row);
    for (final c in children ?? const <AisetTreeNode>[]) {
      walk(c);
    }
    for (final i in items ?? const <AisetTreeNode>[]) {
      walk(i);
    }
  }

  walk(node);
  return rows;
}

/// The `{path: [members]}` capability pins read off the stored
/// baseline rows (a row carries a `capabilities` map only where
/// the case pins it).
Map<String, List<String>> treeCapabilityPins(List<Object?> baselineRows) {
  final pins = <String, List<String>>{};
  for (final raw in baselineRows) {
    final row = raw! as Map<String, Object?>;
    final caps = row['capabilities'];
    if (caps is Map) {
      pins[row['path']! as String] = caps.keys.cast<String>().toList();
    }
  }
  return pins;
}

/// The corpus view principals: every case names one, and the set is
/// shared with the read-views replay so a tree/doctor case cannot
/// disagree with the library about what the permissions are.
Principal _corpusPrincipal(String name) => switch (name) {
      'demo' => Principal.demo(),
      'no_write' => Principal.demo(id: 'n')
          .withoutPermissions(const [AisetPermission.write, AisetPermission.editSecret]),
      'no_secret_edit' =>
        Principal.demo(id: 's').withoutPermissions(const [AisetPermission.editSecret]),
      'no_secret_read' =>
        Principal.demo(id: 'r').withoutPermissions(const [AisetPermission.readSecret]),
      _ => throw StateError('unknown principal $name'),
    };

Resolver _corpusResolver(Object? raw) {
  final layers = (raw! as Map).cast<String, Object?>();
  Map<String, String> read(String key) => {
        for (final entry in ((layers[key] ?? const <String, Object?>{}) as Map)
            .cast<String, Object?>()
            .entries)
          entry.key: entry.value! as String,
      };
  return Resolver(
      overrides: read('overrides'), environment: read('environ'), dotenv: read('dotenv'));
}

AisetDoctorFixRequest _doctorFix(Object? fix) {
  if (fix == true) return const AisetDoctorFixRequest.safe();
  if (fix is String && fix.isNotEmpty && fix != 'none') {
    return AisetDoctorFixRequest.one(AisetDoctorFixClass.tryParse(fix)!);
  }
  if (fix is List) {
    return AisetDoctorFixRequest.classes({
      for (final raw in fix.cast<String>()) AisetDoctorFixClass.tryParse(raw)!,
    });
  }
  return const AisetDoctorFixRequest.none();
}

/// The Dart doctor report in the stored payload's shape:
/// the transport `ok` envelope omitted (the value type has none),
/// each issue's `message` reduced to `hasMessage` (the
/// pipeline-areas convention; the two libraries word one diagnostic
/// differently), content-addressed tokens nulled, and the issue/fix/skip
/// lists kept in order. When the case names a [marker],
/// `markerVisible` is the honest SEC-01 probe: whether the
/// secret value appears anywhere in the serialized report.
Map<String, Object?> doctorDartPayload(
    AisetDoctorReport report, String config, AisetMemoryStorage storage,
    {String? marker}) {
  final asMap = report.toMap();
  final payload = _stripTokens(asMap) as Map<String, Object?>;
  payload.remove('ok');
  payload['issues'] = [
    for (final issue in (asMap['issues']! as List))
      {
        for (final entry in (issue! as Map<String, Object?>).entries)
          if (entry.key != 'message') entry.key: _stripTokens(entry.value),
        'hasMessage': (issue['message'] as String?)?.isNotEmpty ?? false,
      },
  ];
  payload['result'] = 'reported';
  payload['fileUnchanged'] = storage.text == config;
  payload['fileAfter'] = storage.text;
  if (marker != null) {
    payload['markerVisible'] = jsonEncode(_stripTokens(asMap)).contains(marker);
  }
  return payload;
}

void main() {
  final corpus = CompatCorpus.load();

  group('corpus integrity', () {
    test('fixtures/BASELINE records the baseline, generator and counts', () {
      final baseline = corpus.baseline();
      final source = baseline['baseline']! as Map<String, Object?>;
      expect(source['commit'], matches(RegExp(r'^[0-9a-f]{40}$')),
          reason: 'the corpus must be bound to a baseline commit SHA');
      final generator = baseline['generator']! as Map<String, Object?>;
      expect(generator['version'], isNotEmpty);
      expect(generator['sha256'], matches(RegExp(r'^[0-9a-f]{64}$')),
          reason: 'the generator must be identified by version and content hash');
      final counts = baseline['counts']! as Map<String, Object?>;
      for (final area in compatAreas) {
        expect(counts[area], isNotNull, reason: 'no count recorded for $area');
      }
      expect(baseline.containsKey('timestamp'), isFalse,
          reason: 'BASELINE must not carry a per-run timestamp: regenerating '
              'the corpus has to be byte-identical');
    });

    test('recorded counts match the committed case files', () {
      final counts = corpus.baseline()['counts']! as Map<String, Object?>;
      var total = 0;
      for (final area in compatAreas) {
        expect(counts[area], equals(corpus.area(area).length), reason: 'area $area');
        total += corpus.area(area).length;
      }
      expect(counts['total'], equals(total));
    });

    test('every case file is complete and stored in its own area', () {
      for (final area in compatAreas) {
        for (final testCase in corpus.area(area)) {
          expect(testCase.area, equals(area), reason: testCase.file.path);
          expect(testCase.id, isNotEmpty);
          expect(testCase.description, isNotEmpty);
          expect(testCase.classes, isNotEmpty);
          expect(testCase.expected, isNotEmpty);
        }
      }
    });

    test('a registered divergence asserts the correction and keeps the evidence', () {
      // SPEC_.md amendment 38: a wrong baseline output is never a skipped test.
      // The case asserts the corrected behavior, and the bytes the baseline
      // actually produced stay in the fixture as evidence.
      final divergent = [
        for (final area in compatAreas)
          for (final testCase in corpus.area(area))
            if (testCase.divergence != null) testCase,
      ];
      expect(divergent, isNotEmpty,
          reason: 'the corpus must still carry its registered divergences');
      for (final testCase in divergent) {
        final divergence = testCase.divergence!;
        expect(divergence['id'], isA<String>(), reason: '${testCase.id}: no id');
        expect(
            divergence['report'],
            matches(RegExp(
                r'^(?:[AF]\d+|PENDING-A\d+|SPEC5-FLUTTER-EXT|SPEC26-[A-Z]+)$')),
            reason: '${testCase.id}: amendment 38 requires the divergence block to '
                'name the item in the handoff notes for the Python team (a defect A, '
                'the agreed grammar extension F), the numbered placeholder for '
                'a defect not yet filed upstream (PENDING-A<NN>), or a named '
                'SPEC/docs anchor for a divergence the requirements fix '
                'differently from the baseline (SPEC5-FLUTTER-EXT, SPEC26-*). '
                'Anchors stay enumerated, not wildcarded');
        expect((divergence['note']! as String).length, greaterThan(40),
            reason: '${testCase.id}: the divergence must explain the defect');
        expect(divergence.containsKey('correctedOutput'), isFalse,
            reason: '${testCase.id}: the correction is asserted from `expected`; '
                'recording it twice lets the two copies drift');
        final evidence = testCase.baselineEvidence;
        expect(evidence, isNotNull,
            reason: '${testCase.id}: the baseline bytes must remain in the fixture');
        expect(testCase.expected['expectation'], equals('corrected'),
            reason: '${testCase.id}: an authored expectation must say so, so that '
                'no reader takes it for an observed baseline result');
        final asserted = {...testCase.expected}..remove('expectation');
        expect(describeMismatch(evidence, asserted), isNotNull,
            reason: '${testCase.id}: the correction equals the recorded '
                'baseline bytes, so the divergence is stale and must be removed');
      }
    });

    test('a set edit leaves the pointer holding the submitted value', () {
      // The requirement behind every `set`: the addressed position contains the
      // submitted value, and nothing else about the document is invented. Checked
      // against the operation itself, not against our code. (Re-baselined against
      // d4adb45, `operations` carries no divergence case, so the invariant
      // is asserted over the whole accepted `set` population instead of
      // only the corrected one.)
      var checked = 0;
      for (final testCase in corpus.area('operations')) {
        final operation = testCase.operation!;
        if (operation['op'] != 'set') continue;
        if (testCase.expected['ok'] != true) continue;
        checked++;
        final produced = applyCorpusOperation(parse(testCase.input), operation);
        final document = parse(produced);
        final held = document.storedValue(document.find(operation['pointer']! as String));
        final submitted = parse(operation['value_text']! as String).storedValue();
        final mismatch = describeMismatch(held, submitted);
        expect(mismatch, isNull,
            reason: '${testCase.id}: the pointer holds $mismatch');
      }
      expect(checked, greaterThan(0),
          reason: 'no accepted `set` case is registered, so this check would be vacuous');
    });

    test('the corpus covers the required splice behavior classes', () {
      final operations = corpus.area('operations');
      bool covers(bool Function(CompatCase) test) =>
          operations.any(test);
      expect(covers((c) => c.classes.contains('append-marker')), isTrue,
          reason: 'no case covers the append marker');
      expect(
          covers((c) => c.classes.contains('remove') && c.classes.contains('comments')),
          isTrue,
          reason: 'no case covers comment ownership on removal');
      expect(covers((c) => c.classes.contains('value-preserved')), isTrue,
          reason: 'no case covers a rename preserving the value text');
      expect(
          covers((c) => c.classes.contains('move') && c.classes.contains('nested')),
          isTrue,
          reason: 'no move case crosses nesting levels');
      expect(covers((c) => c.classes.contains('no-reserialize')), isTrue,
          reason: 'no case sets a placeholder value text verbatim');
      expect(covers((c) => c.classes.contains('astral')), isTrue,
          reason: 'no case covers astral-plane offsets');
    });
  });

  group('parser acceptance', () {
    for (final testCase in corpus.area('parse_accept')) {
      test('accepts ${testCase.id}', () {
        final document = parse(testCase.input);
        expect(document.toSource(), equals(testCase.input),
            reason: '${testCase.id}: the CST must reproduce its own input');

        final expected = testCase.expected;
        expect(expected['accepted'], isTrue);
        expect(document.sliceOf(document.root), equals(expected['rootText']),
            reason: '${testCase.id}: root span text');
        expect(describeMismatch(document.storedValue(), decodeTagged(expected['storedValue'])),
            isNull,
            reason: '${testCase.id}: stored value');
        expect(document.formatOf(document.root), equals(expected['formatOf']),
            reason: '${testCase.id}: format');
        expect(document.paths(), equals(expected['paths']! as List),
            reason: '${testCase.id}: pointer listing');
      });
    }
  });

  group('parser rejection', () {
    for (final testCase in corpus.area('parse_reject')) {
      test('rejects ${testCase.id}', () {
        expect(testCase.expected['accepted'], isFalse);
        expectCode(testCase.expected['errorCode'] as String?, () => parse(testCase.input));
      });
    }
  });

  group('parsed values', () {
    for (final testCase in corpus.area('values')) {
      test('value ${testCase.id}', () {
        final query = testCase.query!;
        final op = query['op']! as String;
        final pointer = query['pointer']! as String;
        final document = parse(testCase.input);
        final expected = testCase.expected;

        if (expected['ok'] != true) {
          expectCode(expected['errorCode'] as String?,
              () => runCorpusQuery(document, op, pointer));
          return;
        }
        final actual = runCorpusQuery(document, op, pointer);
        // Only stored values are tagged; texts and pointer lists are plain.
        final decoded =
            op == 'stored_value' ? decodeTagged(expected['result']) : expected['result'];
        if (decoded is List) {
          expect(actual, equals(decoded), reason: '${testCase.id}: $op $pointer');
        } else {
          expect(describeMismatch(actual, decoded), isNull,
              reason: '${testCase.id}: $op $pointer');
        }
      });
    }
  });

  group('operations produce the expected source text', () {
    // R3: the grammar-refusal branch inside this replay is written for
    // exactly ONE fixture of the area (the comma-less middle array
    // item, cluster C6). Recording which cases
    // actually took that branch, and pinning the population
    // afterwards, is what keeps a mass parse-refusal — an engine
    // regression that stops reading inputs it used to edit, or a
    // re-pin that moves many cases into the branch — from being
    // absorbed silently.
    final parseRefused = <String>{};

    for (final testCase in corpus.area('operations')) {
      test(testCase.id, () {
        // A fixture whose INPUT the grammar refuses has no
        // document to edit, so the recorded answer is the raw
        // parse refusal. This is the C6 adoption doing its work
        // (`SPEC_.md` "adopted engine semantics": the comma-less
        // member form is now rejected, and the corpus records
        // it as `PARSE_ERROR`): asserting the refusal here keeps the case
        // live and its census intact instead of letting the replay
        // throw before it can say anything.
        final Json5Document document;
        try {
          document = parse(testCase.input);
        } on Json5ParseException catch (error) {
          parseRefused.add(testCase.id);
          expect(testCase.expected['ok'], isFalse,
              reason: '${testCase.id}: the input is refused by the grammar, '
                  'so the baseline can have recorded no accepted edit here');
          expect(testCase.expected['errorCode'], equals(AisetErrorCode.parseError),
              reason: '${testCase.id}: a refused input is recorded as PARSE_ERROR; '
                  'our parser answers ${error.message}');
          expect(testCase.expected.containsKey('output'), isFalse,
              reason: '${testCase.id}: a refused input has no produced source to pin');
          return;
        }
        final expected = testCase.expected;
        if (expected['ok'] != true) {
          expectCode(expected['errorCode'] as String?,
              () => applyCorpusOperation(document, testCase.operation!));
          expect(document.text, equals(testCase.input),
              reason: '${testCase.id}: a rejected edit must not change the '
                  'document it was made from');
          return;
        }
        final produced = applyCorpusOperation(document, testCase.operation!);
        final difference =
            firstByteDifference(utf8.encode(produced), utf8.encode(expected['output']! as String));
        expect(difference, isNull,
            reason: '${testCase.id}: ${difference ?? ''}\n'
                'produced: ${jsonEncode(produced)}\n'
                'expected: ${jsonEncode(expected['output'])}${testCase.divergence == null ? '' : ' (the baseline bytes, kept as evidence, differ: ${jsonEncode(testCase.baselineEvidence!['output'])})'}');

        // Postcondition of every accepted edit, asserted for every case:
        // the produced source re-parses, and the lossless tree reads it back
        // byte-for-byte. The baseline has no such check, which is how its
        // A1-A3 and A9 defects survived its own suite (SPEC_.md amendment 38).
        final reparsed = parse(produced);
        expect(reparsed.toSource(), equals(produced),
            reason: '${testCase.id}: the produced text must round-trip');

        // The untouched regions rule: where the baseline could read its own
        // result back, the produced text must decode to the same value.
        final reparse = expected['reparse'] as Map<String, Object?>?;
        if (reparse != null && reparse['ok'] == true) {
          expect(
              describeMismatch(reparsed.storedValue(), decodeTagged(reparse['storedValue'])),
              isNull,
              reason: '${testCase.id}: the produced text must reparse to the '
                  'baseline value');
          expect(reparsed.paths(), equals(reparse['paths']! as List),
              reason: '${testCase.id}: pointers of the produced text');
        }
      });
    }

    // Declared last so it runs last: the census is what the
    // replay above actually did.
    test('the grammar-refusal branch is exactly the one registered case', () {
      expect(parseRefused, equals(const {'remove_array_item_no_comma_middle'}),
          reason: 'cluster C6 moved exactly one operations input from '
              'editable to grammar-refused; ${parseRefused.length} case(s) took '
              'that branch. More than one means this engine stopped parsing '
              'documents it used to edit; zero means the replay '
              'no longer reaches the branch it was written for.');
    });
  });

  group('getTree subtree snapshots', () {
    // The §4e design A4 tier-1 parity: the executed
    // baseline `service.tree(...)` payload is stored
    // beside the projected contract members, and the Dart
    // `AisetService.getTree` answer is rebuilt into the same
    // projection and compared member by member. A divergence
    // case compares against its corrected rows and keeps the
    // baseline bytes in `baselineEvidence` (`SPEC_.md` amendment 38).
    final treeCases =
        corpus.area('pipeline_views').where((c) => c.query?['op'] == 'tree').toList();

    test('the tree cases are registered in pipeline_views', () {
      expect(treeCases, isNotEmpty,
          reason: 'no getTree case is registered, so this group would be vacuous');
    });

    for (final testCase in treeCases) {
      test(testCase.id, () async {
        final body = testCase.body;
        final query = testCase.query!;
        final storage = AisetMemoryStorage(initialText: body['config']! as String);
        final service = AisetService();
        service.register(AisetDocumentRegistration(
          documentId: 'cfg',
          storage: storage,
          descriptorSource: body['descriptor']! as String,
          resolver: _corpusResolver(body['layers']),
        ));
        final view = query['view']! as String;
        final node = await service.getTree(
          'cfg',
          path: query['pointer']! as String,
          view: view == 'effective' ? AisetTreeView.effective : AisetTreeView.source,
          principal: _corpusPrincipal(body['principal']! as String),
        );

        // The pins are read off the BASELINE rows (the
        // evidence for a divergence case, the expectation
        // otherwise) so the projection asks exactly the questions the
        // baseline answered, whichever answer it then asserts.
        final evidence = testCase.baselineEvidence ?? testCase.expected;
        final expectedRows = testCase.expected['rows']! as List;
        final actual = treeDartProjection(
            node, view, treeCapabilityPins(evidence['rows']! as List));
        expect(describeMismatch(actual, expectedRows), isNull,
            reason: '${testCase.id}: the getTree projection — ${testCase.description}');

        // The read-only promise, asserted on the Dart side for
        // every tree case: a snapshot never changes the stored source.
        expect(storage.text, equals(body['config']),
            reason: '${testCase.id}: getTree must not write');
        expect(evidence['unchanged'], isTrue,
            reason: '${testCase.id}: the baseline did not leave the '
                'source byte-identical, so this pin would be vacuous');
      });
    }
  });

  group('doctor reports and repairs', () {
    // The §4e design B6 tier-1 parity: the executed
    // baseline `service.doctor(...)` report is stored with the
    // content-addressed tokens nulled, the transport `ok`
    // dropped and each issue's message reduced to `hasMessage` (the
    // pipeline-areas convention); the Dart `AisetService.doctor`
    // answer is rebuilt in the same shape and compared,
    // keeping the issue/fix/skip LISTS in order.
    for (final testCase in corpus.area('doctor')) {
      test(testCase.id, () async {
        final body = testCase.body;
        final config = body['config']! as String;
        final storage = AisetMemoryStorage(initialText: config);
        final service = AisetService();
        service.register(AisetDocumentRegistration(
          documentId: 'cfg',
          storage: storage,
          descriptorSource: body['descriptor']! as String,
          resolver: _corpusResolver(body['layers'] ??
              const <String, Object?>{
                'overrides': <String, Object?>{},
                'environ': <String, Object?>{},
                'dotenv': <String, Object?>{},
              }),
        ));
        final report = await service.doctor(
          'cfg',
          principal: _corpusPrincipal(body['principal']! as String),
          fix: _doctorFix(body['fix']),
        );
        final actual = doctorDartPayload(report, config, storage,
            marker: body['secretMarker'] as String?);
        final expected = testCase.expected;
        for (final key in const [
          'result',
          'document',
          'valid',
          'applied',
          'revision',
          'descriptor_revision',
          'new_revision',
          'issues',
          'fixes',
          'skipped',
          'fileUnchanged',
          'fileAfter',
          'markerVisible',
        ]) {
          if (!expected.containsKey(key)) continue;
          expect(describeMismatch(actual[key], expected[key]), isNull,
              reason: '${testCase.id}: $key — ${testCase.description}');
        }
      });
    }
  });
}
