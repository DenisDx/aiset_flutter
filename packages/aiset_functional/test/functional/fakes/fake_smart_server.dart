/// A stateful fake of the PYTHON `aiset_service`
/// backend, for the profile tests.
///
/// NOT the shipped `AisetFakeTransport` itself: this is a
/// test fixture built ON it. Its behavior is a
/// MODEL of the executed baseline (d4adb45) —
/// every rule below is cited and was
/// confirmed by the slice's in-process probes:
///
/// * an ABSENT registered document answers `POST /load`,
///   `GET /value` AND `POST /operations` with 500
///   `STORAGE_ERROR` `Document 'x' does not exist`
///   (`store.py:193-197`; executed) — and NOTHING
///   creates it (`httpd.py:196-320` has no create route);
/// * the revision-pair check (`service.py:1326-1341`)
///   happens only AFTER the state loads, so an absent
///   document answers `STORAGE_ERROR` even with a
///   correct-looking pair, and a present document with a
///   missing/blank pair answers 428 `REVISION_REQUIRED`
///   (executed: `None`/`None`, `""`/`""` and each half alone
///   on a present document → `REVISION_REQUIRED`;
///   on absent → `STORAGE_ERROR`);
/// * a stale revision pair → 409 `REVISION_CONFLICT`
///   with `detail: current=<server> client=<sent>`
///   (executed); a descriptor-revision mismatch → 409 with
///   `detail: current=… client=…` naming the
///   descriptor (`service.py:1336-1341`);
/// * `remove` at a path the DESCRIPTOR does not declare fails
///   all-or-nothing: 422 `VALIDATION_ERROR` whose issue is
///   `{path, rule:"operation", message:"Operation N (remove)
///   failed: Path '…' is not declared by the descriptor"}` and
///   the document is UNTOUCHED (`service.py:899-920`,
///   `_check_operation`→`_node_for(required)`; executed).
///   `drop` at an undeclared key is the admissible
///   deletion (`service.py:958-966` comment "The doctor's
///   operation: remove a key the descriptor does not
///   declare");
/// * `set` replaces the addressed VALUE slice verbatim and
///   creates missing object members (`jsonsrc.py:616-638`,
///   `:622-626`); `remove` deletes the member/item
///   WITH its attached comments (`jsonsrc.py:667-707`);
///   `add` with the `-` token appends at the array end
///   (`jsonsrc.py:641-661`); `rename` re-spells the key token,
///   value and comments untouched (`jsonsrc.py:727-742`).
///   THE STATE-APPLICATION CORE of this fake uses
///   `aiset_core`'s `Json5Document.applySet/applyRemove/applyAdd/applyRename`
///   — the corpus-pinned byte-identical Dart port of those very
///   baseline functions — so "what the server would
///   store" matches the baseline by construction of the
///   parity work, and the adapter's CAS test
///   compares candidate-vs-landed-text exactly the way the real
///   server does. Every rule this model encodes was
///   additionally CONFIRMED by executing the baseline
///   in-process at d4adb45 (the probe outputs
///   are recorded in the 2E-c1 slice report; the
///   report cites the exact lines).
/// * a successful batch stores the candidate, rotates
///   the revision, and answers `{ok, stored:true,
///   revision, commit_report{…uncertain:false…},
///   application{state, active_revision}, changed_paths, valid,
///   issues:[], operations:[…], dry_run:false}`
///   (`service.py:757-835` + `service.py:1595-1629`; executed);
/// * `POST /load/lkg` ADOPTS the newest valid backup as
///   the server's current state and answers `200` with
///   `reason:"explicit_lkg_request"` (`service.py:461-465` +
///   `:1151-1164`); with nothing valid it answers 404
///   `NO_VALID_BACKUP` (`service.py:1153-1159`);
/// * an INVALID (present but unparsable) document answers `POST
///   /load` with `200 invalid_on_disk:true, loaded:"file",
///   effective:{}, reason:"parse…"` (`service.py:1208-1217` +
///   `:1232-1249`) and `GET /value` with the
///   DUMMY state: `exists:true` + `value_text:'{}'`
///   (executed — `Document("{}")` HAS a root
///   node; the empty object would otherwise flow
///   out as a plausible empty document, the trap the
///   profile's invalid branch closes);
/// * when the CURRENT file is invalid but a valid backup exists,
///   `POST /load` FALLS BACK: the answer is the
///   backup's state with `loaded:"lkg"` + `reason` naming the
///   current file's failure (`service.py:1127-1141`; executed).
library;

import 'dart:convert';

import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_remote/aiset_remote.dart';

/// The fake's document state.
class FakeSmartServer {
  FakeSmartServer({
    this.base = '/api/settings',
    this.documentId = 'd',
    String? text,
    List<String> declaredPaths = const [''],
    this.descriptorRevision = 'sha256:55555555555555555555555555555555',
  })  : _text = text,
        declared = declaredPaths.toSet() {
    _revision = text == null ? '' : sourceRevisionOfText(text);
  }

  /// The API base the fake is routed at.
  final String base;

  /// The registered document id.
  final String documentId;

  /// The pointers the descriptor declares
  /// (the fake's stand-in for
  /// `Service._node_for`; a path not listed here is
  /// "not declared by the descriptor").
  final Set<String> declared;

  /// The descriptor revision the write routes demand.
  final String descriptorRevision;

  String? _text;
  late String _revision;
  String? _lkgText;

  /// Whether the CURRENT file is PRESENT BUT UNPARSABLE
  /// (`setCorrupt`); the invalid state is the
  /// dummy (`service.py:1232-1249`): `effective:{}`,
  /// `/value` without text.
  bool invalid = false;

  /// The stored text, or `null` while the document is ABSENT.
  String? get text => _text;

  /// The revision of the current stored state.
  String get revision => _revision;

  /// Requests received, in order, for assertions.
  final List<RemoteRequest> requests = [];

  /// A per-route override applied BEFORE the server's
  /// normal behavior — the injection point for
  /// "500 INTERNAL_ERROR after the write landed", a refused
  /// LOCK_TIMEOUT, etc. Returning `null` falls through.
  RemoteResponse? Function(RemoteRequest request)? intercept;

  /// The `operations` bodies the server received, in order.
  final List<Map<String, Object?>> operationBodies = [];

  /// Marks the document ABSENT-but-present-corrupt:
  /// the file exists and no longer parses (executed:
  /// `/load` reports `invalid_on_disk:true` + `reason`).
  void setCorrupt(String corruptText, {String? backup}) {
    _text = corruptText;
    _revision = sourceRevisionOfText(corruptText);
    invalid = true;
    _lkgText = backup;
  }

  /// Writes bytes the way a writer OUTSIDE this fake
  /// would (the external-edit scenario the
  /// `/load` re-read exposes; executed: `/load`
  /// reports the NEW disk revision while cached state did not).
  void writeExternally(String newText) {
    _text = newText;
    _revision = sourceRevisionOfText(newText);
    invalid = false;
  }

  /// Routes this fake into [fake].
  void wire(AisetFakeTransport fake) {
    fake.route('POST', '$base/load', (r) => _handle('POST /load', r));
    fake.route('GET', '$base/value', (r) => _handle('GET /value', r));
    fake.route('GET', '$base/descriptor', (r) => _handle('GET /descriptor', r));
    fake.route('POST', '$base/operations', (r) => _handle('POST /operations', r));
    fake.route('POST', '$base/load/lkg', (r) => _handle('POST /load/lkg', r));
  }

  RemoteResponse _handle(String route, RemoteRequest request) {
    requests.add(request);
    final override = intercept?.call(request);
    if (override != null) return override;
    return switch (route) {
      'POST /load' => _load(adoptLkg: false),
      'POST /load/lkg' => _loadLkg(),
      'GET /value' => _value(),
      'GET /descriptor' => _json(200, {
          'ok': true,
          'valid': true,
          'document': documentId,
          'descriptor': <String, Object?>{},
          'revision': descriptorRevision,
        }),
      'POST /operations' => _operations(request),
      _ => _notFoundRoute(),
    };
  }

  RemoteResponse _load({required bool adoptLkg}) {
    if (_text == null) {
      // Executed: absent registered document ->
      // 500 STORAGE_ERROR "Document 'x' does not exist".
      return _error(500, 'STORAGE_ERROR', "Document '$documentId' does not exist");
    }
    if (invalid && _lkgText != null) {
      // Executed LKG fallback (service.py:1127-1141): the
      // ADOPTED state is the backup, labeled lkg,
      // with the CURRENT file's failure as reason.
      _adoptLkg();
      return _json(200, _loadBody(loaded: 'lkg', reason: 'parse at /: current file is corrupt'));
    }
    if (invalid) {
      // Invalid with no backup: the dummy state (executed).
      return _json(200, _loadBody(loaded: 'file', reason: 'parse at /: unexpected byte')
        ..['issues'] = [
          {'path': '', 'rule': 'parse', 'message': 'unexpected byte', 'severity': 'error'},
        ]);
    }
    return _json(200, _loadBody(loaded: 'file'));
  }

  Map<String, Object?> _loadBody({required String loaded, String? reason}) => {
        'ok': true,
        'document': documentId,
        'loaded': loaded,
        'revision': _revision,
        'descriptor_revision': descriptorRevision,
        'origin': {'kind': 'file', 'document': documentId},
        'invalid_on_disk': invalid && loaded != 'lkg',
        'effective': _effectiveForState(),
        'provenance': <String, Object?>{},
        'reason': ?reason,
      };

  Object? _effectiveForState() {
    if (invalid) return <String, Object?>{};
    try {
      return Json5Document(_text!, origin: 'fake-effective').storedValue();
    } on Object {
      return <String, Object?>{};
    }
  }

  RemoteResponse _loadLkg() {
    if (_lkgText == null) {
      return _error(404, 'NO_VALID_BACKUP', 'No valid backup is available for this document');
    }
    _adoptLkg();
    return _json(200, _loadBody(loaded: 'lkg', reason: 'explicit_lkg_request'));
  }

  void _adoptLkg() {
    _text = _lkgText;
    _revision = sourceRevisionOfText(_lkgText!);
    invalid = false;
  }

  RemoteResponse _value() {
    if (_text == null) {
      // A state load of an absent doc raises the same
      // STORAGE_ERROR (every route goes through _state;
      // service.py:1105-1110).
      return _error(500, 'STORAGE_ERROR', "Document '$documentId' does not exist");
    }
    if (invalid) {
      // Executed invalid-state shape: the state document
      // is the DUMMY `{}` (service.py:1232-1249 builds
      // `Document("{}")`), its root node EXISTS, and
      // value_text answers the dummy '{}' — the trap:
      // an adapter that trusted /value alone would
      // hand a corrupt file back as an EMPTY VALID
      // document, and the next save would bulldoze it. The
      // profile reads invalid_on_disk from /load FIRST and
      // refuses before ever asking for the slice.
      return _json(200, {
        'ok': true,
        'document': documentId,
        'path': '',
        'view': 'source',
        'exists': true,
        'revision': _revision,
        'descriptor_revision': descriptorRevision,
        'etag': '0' * 64,
        'origin': {'kind': 'file', 'document': documentId},
        'invalid_on_disk': true,
        'format': 'json5',
        'value_text': '{}',
      });
    }
    return _json(200, {
      'ok': true,
      'document': documentId,
      'path': '',
      'view': 'source',
      'exists': true,
      'revision': _revision,
      'descriptor_revision': descriptorRevision,
      'etag': '0' * 64,
      'origin': {'kind': 'file', 'document': documentId},
      'invalid_on_disk': false,
      'format': 'json5',
      'value_text': _rootSlice(_text!),
    });
  }

  RemoteResponse _operations(RemoteRequest request) {
    final body = request.jsonBody! as Map<String, Object?>;
    final expected = body['expected_revision'];
    final expectedDescriptor = body['expected_descriptor_revision'];
    final operations = [
      for (final op in body['operations']! as List) (op as Map).cast<String, Object?>(),
    ];
    operationBodies.add(body);
    // 1. state load (executed: absent file answers
    // STORAGE_ERROR even before any pair logic).
    if (_text == null) {
      return _error(500, 'STORAGE_ERROR', "Document '$documentId' does not exist");
    }
    if (invalid) {
      // The FAKE's choice (the real baseline's
      // corrupt-file write behavior depends on its
      // adopted state): an invalid document
      // refuses writes. The adapter cannot reach
      // this route in that state anyway — its
      // read() throws on invalid_on_disk before any
      // batch is planned.
      return _error(500, 'STORAGE_ERROR', 'Document \'$documentId\' is invalid; load it as last known good first');
    }
    // 2. the pair (service.py:1326-1330; executed:
    // missing/blank/None -> REVISION_REQUIRED).
    if (expected is! String || expected.isEmpty || expectedDescriptor is! String || expectedDescriptor.isEmpty) {
      return _error(428, 'REVISION_REQUIRED',
          'expected_revision and expected_descriptor_revision are required');
    }
    if (expectedDescriptor != descriptorRevision) {
      return _error(409, 'REVISION_CONFLICT', 'Stale descriptor revision; reload the descriptor before saving',
          detail: 'current=$descriptorRevision client=$expectedDescriptor');
    }
    if (expected != _revision) {
      return _error(409, 'REVISION_CONFLICT', 'Stale source revision; re-read the document before saving',
          detail: 'current=$_revision client=$expected');
    }
    if (operations.isEmpty) {
      return _error(400, 'BAD_REQUEST', 'At least one operation is required');
    }
    // 3. + 4. apply + commit through the shared engine.
    final outcome = applyEngine(body);
    return switch (outcome) {
      FakeApplyRefused(:final position, :final kind, :final path, :final message) =>
        _validationRefusal(position, kind, path, message),
      FakeApplied() => operationsAccepted(request),
    };
  }

  /// The apply engine the route and the test-injection helpers
  /// share: validates each op against the descriptor-declaration
  /// model, applies sequentially with the core's port of the
  /// baseline's `apply_*`, and commits.
  ///
  /// PUBLIC test surface: a test that wants "the write
  /// landed but the response is wrong" (the
  /// post-commit-crash class) calls this directly and then
  /// answers with its own envelope.
  FakeApplyOutcome applyEngine(Map<String, Object?> body) {
    final operations = [
      for (final op in body['operations']! as List) (op as Map).cast<String, Object?>(),
    ];
    var text = _text!;
    for (var position = 0; position < operations.length; position++) {
      final op = operations[position];
      final kind = op['op'] as String? ?? '';
      final path = op['path'] as String? ?? '';
      final isAppend = kind == 'add' && path.endsWith('/-');
      final checkedPath = isAppend ? path.substring(0, path.length - 1) : path;
      final isDeclared = declared.contains(checkedPath);
      if (kind == 'drop') {
        if (isDeclared) {
          return FakeApplyRefused(position, kind, path,
              "Path '$path' is declared; use remove, not drop");
        }
      } else if (!isDeclared) {
        return FakeApplyRefused(
            position, kind, path, "Path '$path' is not declared by the descriptor");
      }
      try {
        final document = Json5Document(text, origin: 'fake-server-apply');
        text = switch (kind) {
          'set' => document.applySet(path, op['value_text']! as String),
          'remove' => document.applyRemove(path),
          'add' => document.applyAdd(path, op['value_text']! as String),
          'rename' => document.applyRename(path, op['to']! as String),
          // The baseline's own drop semantics: apply_remove of the
          // undeclared key (service.py:859-863).
          'drop' => document.applyRemove(path),
          _ => throw FormatException('Unknown operation $kind'),
        };
      } on Object catch (error) {
        return FakeApplyRefused(position, kind, path, '$error');
      }
    }
    // Commit: rotate revision.
    _text = text;
    _revision = sourceRevisionOfText(text);
    return const FakeApplied();
  }

  /// Applies the request's batch with the FULL gate (the
  /// route behavior) — used by tests that replace the
  /// operations route but still want the state
  /// change.
  void applyOperationsLikeBaseline(RemoteRequest request) {
    final body = request.jsonBody! as Map<String, Object?>;
    applyEngine(body);
  }

  /// The executed success half of `OperationsResult.to_dict`
  /// (`service.py:1595-1629`) for the CURRENT state.
  RemoteResponse operationsAccepted(RemoteRequest request) {
    final body = request.jsonBody! as Map<String, Object?>;
    return _json(200, {
      'ok': true,
      'document': documentId,
      'valid': true,
      'dry_run': false,
      'operations': body['operations'],
      'issues': <Object?>[],
      'revision': _revision,
      'descriptor_revision': descriptorRevision,
      'stored': true,
      'application': {'state': 'restart_required', 'active_revision': _revision},
      'changed_paths': [
        for (final op in body['operations']! as List) (op as Map)['path'] ?? '',
      ],
      'commit_report': {
        'document': documentId,
        'committed': true,
        'revision': _revision,
        'uncertain': false,
        'detail': '',
      },
    });
  }

  /// The current `GET /value` answer for the server's state
  /// (route behavior, exposed for injected routes).
  RemoteResponse valueResponse() => _value();

  RemoteResponse _validationRefusal(int position, String kind, String path, String message) =>
      _error(422, 'VALIDATION_ERROR', 'Staged operations are invalid', issues: [
        {
          'path': path,
          'rule': 'operation',
          'message': 'Operation ${position + 1} ($kind) failed: $message',
          'severity': 'error',
        },
      ]);

  /// The root-slice view of the CURRENT stored text — what
  /// `GET /value` at the root pointer would answer, and
  /// therefore what a pipeline candidate (built from the
  /// adapter's read) must equal after a committed write.
  String? get storedRootSlice => text == null ? null : _rootSlice(text!);

  static String _rootSlice(String text) {
    // The root value span: everything before the first
    // value byte and after its last is outer trivia (executed
    // rule; the CST's span gives the boundary).
    final document = Json5Document(text, origin: 'fake-root-slice');
    return document.sliceOf(document.root);
  }

  RemoteResponse _error(int status, String code, String message,
          {String? detail, List<Map<String, Object?>> issues = const []}) =>
      _json(status, {
        'ok': false,
        'error': {
          'code': code,
          'message': message,
          if (issues.isNotEmpty) 'issues': issues,
          'detail': ?detail,
        },
      });

  RemoteResponse _notFoundRoute() => _json(404, {
        'ok': false,
        'error': {'code': 'NOT_FOUND', 'message': 'Not found'},
      });

  RemoteResponse _json(int status, Map<String, Object?> body) =>
      RemoteResponse.http(status, bodyText: jsonEncode(body));
}

/// The apply-engine's verdict.
sealed class FakeApplyOutcome {
  const FakeApplyOutcome();
}

/// The batch applied and committed.
final class FakeApplied extends FakeApplyOutcome {
  const FakeApplied();
}

/// Operation [position] of kind [kind] at [path] was refused
/// (the executed 422 `operation`-rule shape,
/// `service.py:878-886`); nothing was written.
final class FakeApplyRefused extends FakeApplyOutcome {
  const FakeApplyRefused(this.position, this.kind, this.path, this.message);

  /// The zero-based index of the failing operation.
  final int position;

  /// The operation kind.
  final String kind;

  /// The pointer the operation addressed.
  final String path;

  /// The refusal reason the baseline would name.
  final String message;
}
