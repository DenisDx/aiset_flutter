/// Doctor corpus cases for `tool/generate_corpus.dart` (slice 4e V3b).
///
/// Every entry names one descriptor, one initial document and one `fix`
/// request, and is **executed against the Python baseline** by
/// `tool/python/corpus_driver.py` (`run_doctor_case`). The expectation is the
/// report the baseline produced, never what prose says; the observable
/// shape is the baseline's own `DoctorReport.to_dict` (`doctor.py:137`) with
/// every content-addressed revision token nulled (the design's determinism
/// rule) and each issue's message text reduced to `hasMessage`
/// (the same convention the pipeline areas use, so the two libraries'
/// different wording of one diagnostic is never mistaken for a divergence).
///
/// The area is `doctor` (`fixtures/python_compat/doctor/`). Amendment 24 lists
/// "doctor reports and repairs" as a checked area and none existed before
/// this slice. The scenario list is the proposal §4e design B6
/// minimum set, each case justified by the exact baseline
/// execution it reproduces (the probe id is named in the description).
///
/// The `fix` argument follows the baseline `_normalise_classes`
/// vocabulary (`doctor.py:450`): `none` is the report-only default,
/// `true` requests the safe `clamp` class, a single string names one
/// class and a list names several. `no_write` is a principal without
/// `settings_write` (so a requested repair is skipped, not thrown);
/// `no_secret_edit` has the secret READ permission but not the secret EDIT one.
library;

import 'corpus_cases.dart';

// -- the shared descriptors -------------------------------------------

/// The plain repairable document's descriptor: a clamped int, a couple
/// of untouched leaves, a two-alternative union and no secret, so a
/// repair never touches a protected position.
const String _doctorDescriptor = '''
{ descriptor_version: "1.0", project: "p", config_version: "1",
  root: { type: "object", children: {
    port:    { type: "int", minimum: 1, maximum: 65535 },
    host:    { type: "string" },
    enabled: { type: "bool" },
    level:   { type: "union", children_options: [ { type: "int" }, { type: "string" } ] },
    workers: { type: "int" },
  } } }
''';

/// The descriptor of design B4's secret-posture proofs: an open object whose
/// CHILDREN are secret (so an undeclared key under it is NOT `_blocked`, and
/// the repair is attempted and refused by the WRITE
/// path), and — for the blocked-leaf case — the secret
/// container that the classifier stops one level above.
const String _secretDescriptor = '''
{ descriptor_version: "1.0", project: "p", config_version: "1",
  root: { type: "object", children: {
    enabled: { type: "bool" },
    creds:   { type: "object", secret: true, children: {
      token: { type: "string" } } } } } }
''';

/// The same open-`creds`-with-secret-children shape, isolated for
/// the write-path refusal case.
const String _secretSubtreeDescriptor = '''
{ descriptor_version: "1.0", project: "p", config_version: "1",
  root: { type: "object", children: {
    enabled: { type: "bool" },
    creds:   { type: "object", children: {
      api_token: { type: "string", secret: true },
      passphrase: { type: "string", secret: true } } } } } }
''';

/// The coerce descriptor: an int and a bool, each of which a
/// quoted-string value can either unambiguously convert to or not.
const String _coerceDescriptor = '''
{ descriptor_version: "1.0", project: "p", config_version: "1",
  root: { type: "object", children: {
    admin_port: { type: "int" },
    enabled:    { type: "bool" },
  } } }
''';

// -- the documents ------------------------------------------------------------

const String _clampAndStale =
    '{ port: 70000, host: "h", enabled: true, workers: 2, stale_key: 1 }\n';
const String _clampOnly = '{ port: 70000, host: "h", enabled: true, workers: 2 }\n';
const String _clampAndUnion = '{ port: 70000, level: [1, 2] }\n';
const String _secretLeaf = '{ enabled: true, creds: { token: 4242 } }\n';
const String _secretSubtreeDoc = '{ enabled: true,\n'
    '  creds: { api_token: "Sk-Mk-Secret-Value", passphrase: "other",\n'
    '           junk_key: 1 } }\n';
const String _ambiguousCoerce = '{ admin_port: "12a", enabled: true }\n';
const String _cleanCoerce = '{ admin_port: "9000", enabled: "true" }\n';
const String _typoDoc = '{ host: "h", enabld: true }\n';
const String _unparseable = '{ this is not json5 ';
const String _cleanDoc =
    '{ port: 80, host: "h", enabled: true, workers: 2, level: 3 }\n';

const List<String> _allClasses = ['clamp', 'coerce', 'drop_unknown'];

// -- the case builder -----------------------------------------------------

CorpusCase _doctor(
  String id,
  String description,
  List<String> classes, {
  required String descriptor,
  required String config,
  required Object? fix,
  String principal = 'demo',
  String? secretMarker,
  Map<String, Object?>? divergence,
}) =>
    CorpusCase(
      id: id,
      description: description,
      classes: [...classes, 'doctor'],
      kind: 'doctor',
      input: config,
      payload: {
        'area': 'doctor',
        'descriptor': descriptor,
        'config': config,
        'fix': fix,
        'principal': principal,
        if (secretMarker != null) 'secretMarker': secretMarker,
      },
      divergence: divergence,
    );

// -- the B6 minimum scenario set --------------------------------------------------

List<CorpusCase> _doctorCases() => [
      _doctor(
        'doctor_report_only',
        'Design B6.1 (probe D1/D4): a mixed broken document with fix=none '
            'reports each issue with its fix class and skips every '
            'repair as "class not requested", applying nothing and '
            'leaving the file byte-identical.',
        const ['report', 'clamp', 'drop_unknown', 'rejection'],
        descriptor: _doctorDescriptor,
        config: _clampAndStale,
        fix: 'none',
      ),
      _doctor(
        'doctor_safe_apply_ok',
        'Design B6.2 (probe D3): the only violation is a clamped maximum, so '
            'fix=true (the safe class) applies one set repair, reports '
            'applied=true with a new revision, and the file now holds the '
            'clamped bound.',
        const ['apply', 'clamp', 'accept'],
        descriptor: _doctorDescriptor,
        config: _clampOnly,
        fix: true,
      ),
      _doctor(
        'doctor_full_apply_all_classes',
        'Design B2 (probe D3, all three classes requested): a clampable '
            'maximum plus an undeclared key, repaired with fix=[clamp,coerce,'
            'drop_unknown] into one set + one drop batch, applied=true, '
            'valid=true.',
        const ['apply', 'clamp', 'drop_unknown', 'accept'],
        descriptor: _doctorDescriptor,
        config: _clampAndStale,
        fix: _allClasses,
      ),
      _doctor(
        'doctor_partial_refuses',
        'Design B5/DOC-01 (probe D6): a clampable maximum together with a '
            'report-only union violation — the requested batch cannot '
            'make the document fully valid, so the doctor skips it with "the '
            'document would still be invalid", applies nothing and '
            'leaves the file byte-identical. The atomic batch composes with '
            'the all-repaired-or-nothing gate.',
        const ['apply', 'clamp', 'rejection', 'doc-01'],
        descriptor: _doctorDescriptor,
        config: _clampAndUnion,
        fix: _allClasses,
      ),
      _doctor(
        'doctor_forbidden_skip',
        'Design B6.4 (probe D4): a repairable document with a repair '
            'requested by a principal that lacks settings_write — every '
            'requested path is skipped with "forbidden: Principal \'n\' lacks '
            'settings_write", nothing is applied and the file is unchanged.',
        const ['apply', 'forbidden', 'rejection'],
        descriptor: _doctorDescriptor,
        config: _clampAndStale,
        fix: _allClasses,
        principal: 'no_write',
      ),
      _doctor(
        'doctor_secret_blocked',
        'Design B6.5 (probe D7/D7b): a type error on a secret leaf — '
            'the classifier marks it blocked (fix=null, no before/after), so no '
            'repair is planned and the secret value never appears anywhere in '
            'the serialized report (markerVisible pins this).',
        const ['secret', 'blocked', 'rejection'],
        descriptor: _secretDescriptor,
        config: _secretLeaf,
        fix: _allClasses,
        secretMarker: '4242',
      ),
      _doctor(
        'doctor_secret_subtree_denied',
        'Design B6.6 (probe C2): an undeclared key under an OPEN object whose '
            'children are secret — the key is not itself '
            'blocked, so drop_unknown is planned and the WRITE authorization '
            '(the editSecret gate inside applyOperations) refuses it with '
            '"Path \'/creds\' is a secret subtree"; the secret value '
            'never appears in the report.',
        const ['secret', 'forbidden', 'rejection'],
        descriptor: _secretSubtreeDescriptor,
        config: _secretSubtreeDoc,
        fix: _allClasses,
        principal: 'no_secret_edit',
        secretMarker: 'Sk-Mk-Secret-Value',
      ),
      _doctor(
        'doctor_coerce_applied',
        'Design B2 (probe D5): quoted-string values that are unambiguous '
            'literals for their declared type are coerced — '
            '"9000" to the int 9000 and "true" to the bool true '
            '— both repairs set, applied=true.',
        const ['apply', 'coerce', 'accept'],
        descriptor: _coerceDescriptor,
        config: _cleanCoerce,
        fix: _allClasses,
      ),
      _doctor(
        'doctor_coerce_ambiguous',
        'Design B6.9 (baseline doctor.py:_coerce): an int node holding the '
            'quoted string "12a" — the literal is not unambiguously an int, '
            'so _coerce returns None, the issue stays fix=null, no '
            'repair is planned and the file is unchanged.',
        const ['coerce', 'blocked', 'rejection'],
        descriptor: _coerceDescriptor,
        config: _ambiguousCoerce,
        fix: 'coerce',
      ),
      _doctor(
        'doctor_rename_hint',
        'Design B6.7 (probe D11): a typo key close to a declared one gets a '
            'rename suggestion on its undeclared_field issue '
            '(the edit-distance hint), while the drop_unknown '
            'class stays unrequested under fix=true.',
        const ['report', 'drop_unknown', 'rename-hint'],
        descriptor: _doctorDescriptor,
        config: _typoDoc,
        fix: true,
      ),
      _doctor(
        'doctor_parse_error',
        'Design B6.8 (probe D9): an unparseable document answers one '
            'rule="parse" issue at the root path "", valid=false, '
            'with no repairs and the file byte-identical.',
        const ['parse', 'rejection'],
        descriptor: _doctorDescriptor,
        config: _unparseable,
        fix: _allClasses,
      ),
      _doctor(
        'doctor_clean_report',
        'Design B (probe D12): a fully valid document, all classes requested, '
            'answers valid=true with no issues, no fixes, no skips, '
            'applied=false, and the file byte-identical.',
        const ['report', 'accept'],
        descriptor: _doctorDescriptor,
        config: _cleanDoc,
        fix: _allClasses,
      ),
    ];

/// The `doctor` area catalog.
List<CorpusCase> doctorCases() => [
      ..._doctorCases(),
    ];
