part of 'pipeline.dart';

/// The doctor of `SPEC.md` amendment 9: diagnose one document and, only when
/// explicitly asked, repair the mechanically fixable part of it
/// (`SPEC.md` amendment 14's mandatory `doctor` surface; acceptance DOC-01;
/// the §4e design part B).
///
/// The repair surface is deliberately three classes wide and no wider:
///
/// | Class | Repair | Why it is in this class |
/// |---|---|---|
/// | `clamp` | move a number to its declared bound | the bound is a fact the descriptor states |
/// | `coerce` | `"8080"` to `8080`, an unambiguous literal | a quoted number can be deliberate |
/// | `drop_unknown` | remove an undeclared key | lossy: it can be a typo or a future field |
///
/// Everything else — `const`, `enum`, `pattern`, a length bound, `required`, a
/// union that names no undeclared key, an unresolved template, a secret or
/// read-only position — is REPORTED with [AisetDoctorIssue.fix] null: it needs a
/// decision the library cannot make. A report-only issue is a fact, not a
/// failure of the doctor.
///
/// The classifier is NOT a second validator: the issues it
/// annotates are the ones the existing resolver and value validator already
/// produced for this document's own snapshot
/// ([AisetService.doctor] reads the cached state or one `_reload`), and
/// every annotation is decided from that rule vocabulary plus the
/// descriptor node governing the pointer.
///
/// **Report-only unless `fix` requests a repair, and any write is delegated to
/// [AisetService.applyOperations].** Nothing in this file writes: it plans
/// operations and the service hands them to [AisetService.applyOperations] as ONE
/// atomic conditional batch (design B3, `SPEC.md` amendment 8) — the same
/// mechanism the executed baseline's doctor uses (`doctor.py:255`,
/// `service.apply_operations`). That is what keeps the pipeline at its two
/// commit call sites, and adding a third commit call site here is
/// forbidden (T-61 / DECISION(notify-gate)).
///
/// The observable behavior is pinned by `test/functional/doctor_test.dart`
/// (the design's D1/D2/D3/D4/D6/D7/D7b/D9/D11/C2 scenarios). The tier-1
/// `doctor/` parity area of design B6 is a separate follow-on slice.

// -- the result types ---------------------------------------------------------

/// The repair classes the doctor knows, under the baseline's own names
/// (`doctor.py:43` `FIX_CLASSES`).
enum AisetDoctorFixClass {
  /// Move a number to its declared minimum or maximum. The only SAFE class,
  /// i.e. the whole of the baseline's `SAFE_CLASSES` and therefore of
  /// [AisetDoctorFixRequest.safe]: a bound is a fact the descriptor states.
  clamp('clamp'),

  /// Replace a quoted string with the unambiguous literal it holds. A quoted
  /// number can be deliberate, so it is never part of the safe set.
  coerce('coerce'),

  /// Remove an object key the descriptor does not declare. Lossy — it can be a
  /// typo or a field of a newer schema — so it is never part of the safe set.
  dropUnknown('drop_unknown');

  const AisetDoctorFixClass(this.label);

  /// The wire and envelope spelling.
  final String label;

  /// The class named by [label], or `null` for an unknown name.
  static AisetDoctorFixClass? tryParse(String label) {
    for (final value in AisetDoctorFixClass.values) {
      if (value.label == label) return value;
    }
    return null;
  }

  @override
  String toString() => 'AisetDoctorFixClass($label)';
}

/// The `fix` argument of [AisetService.doctor]: which repair classes to apply.
///
/// It carries the baseline's `_normalise_classes` semantics (`doctor.py:450`)
/// in Dart's type system:
///
/// | baseline `fix` | Dart | classes |
/// |---|---|---|
/// | `False` / omitted | [AisetDoctorFixRequest.none] | none (report-only) |
/// | `True` | [AisetDoctorFixRequest.safe] | `{clamp}` |
/// | `"coerce"` | [AisetDoctorFixRequest.one] | `{coerce}` |
/// | `["clamp", "drop_unknown"]` | [AisetDoctorFixRequest.classes] | those |
/// | `["nope", "clamp"]` | [AisetDoctorFixRequest.names] | a CALLER error |
///
/// The unknown-name row is a strict order, not a nicety:
/// [AisetService.doctor] reads [resolved] FIRST and lets the `BAD_REQUEST`
/// [AisetFailure] escape before it resolves the document or touches the
/// store, so an invalid class set is never reported as a `skipped` entry (design
/// B1). The baseline performs this validation only after it has found
/// something to repair; the Dart order is the stricter one the design fixes,
/// and the difference is documented on [AisetService.doctor].
///
/// TODO(4e-core-doctor-wire): the transport codec that maps the JSON `fix`
/// field (`false`/`true`/a class name/a list of names) onto these constructors
/// lands with the remote surface; [names] is its list/string form.
final class AisetDoctorFixRequest {
  /// No repair at all: report only. The default of [AisetService.doctor].
  const AisetDoctorFixRequest.none()
      : _single = null,
        _classes = null,
        _unknownNames = null;

  /// The safe auto-repair — the baseline's `fix: true`:
  /// [AisetDoctorFixClass.clamp] and nothing else.
  const AisetDoctorFixRequest.safe()
      : _single = AisetDoctorFixClass.clamp,
        _classes = null,
        _unknownNames = null;

  /// Exactly one class: the baseline's string form.
  const AisetDoctorFixRequest.one(AisetDoctorFixClass clazz)
      : _single = clazz,
        _classes = null,
        _unknownNames = null;

  /// An explicit set of classes: the baseline's list form.
  const AisetDoctorFixRequest.classes(Set<AisetDoctorFixClass> classes)
      : _single = null,
        _classes = classes,
        _unknownNames = null;

  /// The wire form of the `fix` argument: the baseline accepts `false`,
  /// `true`, one class name, or a list of class names, and the list/string
  /// element is exactly what this constructor takes. A caller that already
  /// knows its classes uses [one] or [classes].
  factory AisetDoctorFixRequest.names(Iterable<String> names) {
    final classes = <AisetDoctorFixClass>{};
    final unknown = <String>{};
    for (final name in names) {
      final parsed = AisetDoctorFixClass.tryParse(name);
      if (parsed == null) {
        unknown.add(name);
      } else {
        classes.add(parsed);
      }
    }
    if (unknown.isNotEmpty) return AisetDoctorFixRequest._unknown(unknown);
    return AisetDoctorFixRequest.classes(classes);
  }

  /// A request that carries class names the doctor does not know. Reading
  /// [resolved] throws the baseline's `BAD_REQUEST`; [isNone] is false so
  /// the request cannot be mistaken for the report-only default,
  /// and no code path gets as far as asking.
  const AisetDoctorFixRequest._unknown(this._unknownNames)
      : _single = null,
        _classes = null;

  /// The one class the baseline's scalar form asked for.
  final AisetDoctorFixClass? _single;

  /// The explicit class set, or `null` for the scalar forms.
  final Set<AisetDoctorFixClass>? _classes;

  /// The wire names no class answers to, or `null`.
  final Set<String>? _unknownNames;

  /// The requested classes, de-duplicated.
  ///
  /// Throws [AisetFailure] with `BAD_REQUEST` and the baseline's
  /// `Unknown fix class(es): <name>` wording — sorted, and the names come from
  /// the request, never from a document value — when the request carried a
  /// name that is not one of [AisetDoctorFixClass]. [AisetService.doctor]
  /// consults this BEFORE any read, which is what makes the failure a caller
  /// error rather than a `skipped` entry (design B1).
  Set<AisetDoctorFixClass> get resolved {
    final unknown = _unknownNames;
    if (unknown != null) {
      final names = unknown.toList()..sort();
      throw AisetFailure(
          AisetErrorCode.badRequest, 'Unknown fix class(es): ${names.join(', ')}');
    }
    return <AisetDoctorFixClass>{
      ?_single,
      ...?_classes,
    };
  }

  /// Whether no repair at all is requested. A request carrying an unknown
  /// name is not a report-only one: it is a caller error, and [resolved]
  /// says so.
  bool get isNone =>
      _unknownNames == null && _single == null && (_classes?.isEmpty ?? true);

  @override
  String toString() {
    final single = _single;
    final names = <String>[
      if (single != null) single.label,
      for (final value in _classes ?? const <AisetDoctorFixClass>{}) value.label,
    ];
    return 'AisetDoctorFixRequest(${names.join(', ')})';
  }
}

/// One problem of the document, annotated with the repair that could handle it
/// (the baseline's `DoctorIssue.to_dict`, `doctor.py:67`).
///
/// The always-present keys are [path], [rule], [message], [severity] and
/// [fix]. The rest mirror the baseline's conditional keys, and the same conditions
/// decide whether a consumer sees them:
///
/// * [suggestion], [fixPath] — present when the classifier had one to offer.
///   [fixPath] is reported only when it differs from [path], as the baseline's
///   `if self.fix_path and self.fix_path != self.path` rule does.
/// * [before] and [after] — emitted exactly when [hasValues] is true, which
///   is the baseline's `if self.fix` rule: a repair with no value change of
///   its own (`drop_unknown`) still reports both, as null.
/// * [line] and [column] — present when the position could be located. The
///   diagnosis is the snapshot's own issue list, which is the validator's
///   output and carries no source position; the baseline's doctor
///   reports none either, and the field is kept for the one
///   position a future slice can name (design B1).
/// * [resolved] — present when true, i.e. only on an issue a repair this call
///   applied actually fixed.
///
/// The leak-safety of the whole surface rests on these two
/// rules together: a position the classifier must not name
/// ([AisetService.doctor]'s blocked-path rule) has no [fix] and therefore
/// [hasValues] false and no [before]/[after] — so a secret value can
/// not reach a report even when the same secret makes a validator issue
/// (`SPEC.md` SEC-01, "on every surface"). [toString] and [toMap] name rules
/// and pointers only; a validator message never contains a
/// value (`SPEC.md` amendment 26).
final class AisetDoctorIssue {
  /// Creates one annotated issue.
  const AisetDoctorIssue({
    required this.path,
    required this.rule,
    required this.message,
    required this.severity,
    required this.fix,
    this.line,
    this.column,
    this.suggestion,
    this.fixPath,
    this.hasValues = false,
    this.before,
    this.after,
    this.resolved = false,
  });

  /// The pointer of the value the issue is about; `''` for the whole document
  /// (the `parse` rule).
  final String path;

  /// The validator's stable rule name: `type`, `minimum`, `maximum`,
  /// `undeclared_field`, `union`, `required`, `const`, `enum`, `pattern`,
  /// `unresolved_template`, `parse`, …
  final String rule;

  /// Short human-readable reason. It carries no configured value, which is
  /// what lets a report about a secret position stay safe.
  final String message;

  /// Whether the issue rejects the document.
  final AisetSeverity severity;

  /// The repair class that could fix this, or `null` when the issue is
  /// report-only — including every position the classifier refuses to name a
  /// class for: a secret, read-only or `const` ancestor, an ambiguous literal, a
  /// rule with no mechanical answer.
  final AisetDoctorFixClass? fix;

  /// 1-based source line of [path], when the diagnosis located it.
  final int? line;

  /// 1-based source column of [path], when the diagnosis located it.
  final int? column;

  /// A hint for the human: the rename suggestion for a near-miss typo
  /// key, or the note that a required value has no default to add.
  final String? suggestion;

  /// The pointer the repair would address, when it is not [path]: a union
  /// violation is reported at the union and repaired at the undeclared key
  /// inside it.
  final String? fixPath;

  /// Whether the baseline would emit the `before`/`after` keys for this issue,
  /// i.e. whether it names a repair. A repair whose value is a removal still
  /// sets this, with both values null.
  final bool hasValues;

  /// The value a repair would replace, when [hasValues].
  final Object? before;

  /// The value a repair would write, when [hasValues].
  final Object? after;

  /// Whether a repair applied by this very call fixed this issue.
  final bool resolved;

  /// The pointer a repair of this issue would address: [fixPath] when the
  /// classifier named one, [path] otherwise — the baseline's
  /// `issue.fix_path or issue.path`.
  String get repairTarget => fixPath ?? path;

  /// The transport-neutral envelope, in the baseline's key order and with the
  /// baseline's conditional keys.
  Map<String, Object?> toMap() => {
        'path': path,
        'rule': rule,
        'message': message,
        'severity': severity.label,
        'fix': fix?.label,
        if (line != null) 'line': line,
        if (column != null) 'column': column,
        if (suggestion != null && suggestion!.isNotEmpty) 'suggestion': suggestion,
        if (fixPath != null && fixPath != path) 'fix_path': fixPath,
        if (hasValues) 'before': before,
        if (hasValues) 'after': after,
        if (resolved) 'resolved': true,
      };

  @override
  String toString() =>
      'AisetDoctorIssue($rule at ${path.isEmpty ? '<root>' : path}, ${severity.label}'
      '${fix == null ? '' : ', fix: ${fix!.label}'})';
}

/// One repair that was applied (the baseline's `DoctorFix.to_dict`,
/// `doctor.py:103`).
///
/// The baseline's internal `operation` field is planning state and is not
/// part of the report; these six keys are its serialized shape, with [action]
/// one of `set` or `drop` and the wire key `class` mapped to [fixClass] because
/// `class` is reserved in Dart.
final class AisetDoctorFix {
  /// Creates one applied repair.
  const AisetDoctorFix({
    required this.path,
    required this.action,
    required this.rule,
    required this.fixClass,
    required this.before,
    required this.after,
  });

  /// The pointer the repair addressed — the operation's own target, which for a
  /// union repair is the undeclared key rather than the union.
  final String path;

  /// The operation kind that carried it out: `set` or `drop`.
  final String action;

  /// The rule the repair answers.
  final String rule;

  /// Which of the three classes this repair belongs to.
  final AisetDoctorFixClass fixClass;

  /// The value replaced; `null` for a `drop`, which has no value to report.
  final Object? before;

  /// The value written; `null` for a `drop`.
  final Object? after;

  /// The transport-neutral envelope, in the baseline's key order.
  Map<String, Object?> toMap() => {
        'path': path,
        'action': action,
        'rule': rule,
        'class': fixClass.label,
        'before': before,
        'after': after,
      };

  @override
  String toString() => 'AisetDoctorFix(${fixClass.label} $action $path, $rule)';
}

/// One planned repair that was not applied, and why (the baseline's
/// `DoctorSkipped.to_dict`).
final class AisetDoctorSkip {
  /// Creates one skip.
  const AisetDoctorSkip({required this.path, required this.reason});

  /// The pointer of the repair that was not carried out.
  final String path;

  /// The reason, kept in the baseline's own words so one wording serves
  /// every surface:
  ///
  /// * `class not requested: <class>` — the repair is valid and its class was not
  ///   asked for, which includes the report-only default.
  /// * `forbidden: <message>` — the principal lacks `settings_write`. The
  ///   message is the pipeline's own `FORBIDDEN` wording and never a value.
  /// * `the document would still be invalid: <path> [<rule>][, …]` — DOC-01's
  ///   all-repaired-or-nothing gate, naming every blocking issue of the
  ///   would-be candidate (see [AisetService.doctor]).
  /// * the message of the delegated write's own refusal — for a repair
  ///   under a secret subtree that is
  ///   `Path '<pointer>' is a secret subtree`, the existing
  ///   `SECRET_ACCESS_DENIED` wording of `authorization.dart` (design B4: the
  ///   doctor adds no second secret gate).
  final String reason;

  /// The transport-neutral envelope.
  Map<String, Object?> toMap() => {'path': path, 'reason': reason};

  @override
  String toString() => 'AisetDoctorSkip($path, $reason)';
}

/// The answer of [AisetService.doctor] (the baseline's `DoctorReport.to_dict`,
/// `doctor.py:137`).
///
/// The baseline's wire envelope adds `ok: true` around these fields; that belongs
/// to the transport (`SPEC.md` amendment 10 — the `aiset_remote` codec re-adds it
/// exactly as it does for every other result), so the Dart value has no `ok`.
/// [revision] and [descriptorRevision] name the state the diagnosis was made
/// against and [newRevision] the state a repair produced, so a caller can tell
/// "nothing was wrong" from "nothing was done".
final class AisetDoctorReport {
  /// Creates a report.
  const AisetDoctorReport({
    required this.document,
    required this.revision,
    required this.descriptorRevision,
    required this.valid,
    required this.issues,
    required this.fixes,
    required this.skipped,
    required this.applied,
    required this.newRevision,
  });

  /// The registered document id.
  final String document;

  /// The source revision the document was diagnosed at.
  final String revision;

  /// The descriptor revision it was diagnosed against.
  final String descriptorRevision;

  /// Whether the document is valid AS THIS REPORT DESCRIBES IT: false while
  /// a blocking issue stands, and true when the repairs this call applied
  /// left nothing blocking. So a caller reads "is it OK now", never
  /// "did the diagnosis run" (design B4).
  final bool valid;

  /// Every problem of the document, annotated with the class that could repair
  /// it, in the validator's own walk order.
  final List<AisetDoctorIssue> issues;

  /// The repairs that were applied, in plan order — the order the issues produced
  /// them, which is the baseline's `report.fixes = requested`. The batch
  /// [applied] them in a different, applicability-safe order (design B3).
  final List<AisetDoctorFix> fixes;

  /// Every repair that was planned and not applied, with its reason.
  final List<AisetDoctorSkip> skipped;

  /// Whether this call wrote the document.
  final bool applied;

  /// The revision the repair produced, or `null` when nothing was written.
  final String? newRevision;

  /// The transport-neutral envelope, in the baseline's key order minus the
  /// transport's own `ok`.
  Map<String, Object?> toMap() => {
        'document': document,
        'revision': revision,
        'descriptor_revision': descriptorRevision,
        'valid': valid,
        'issues': [for (final issue in issues) issue.toMap()],
        'fixes': [for (final fix in fixes) fix.toMap()],
        'skipped': [for (final skip in skipped) skip.toMap()],
        'applied': applied,
        'new_revision': newRevision,
      };

  /// Names the document, its state and the counts — never an issue message and
  /// never a `before`/`after` value, so the debug surface cannot leak a
  /// secret either (`SPEC.md` SEC-01, amendments 26 and 36).
  @override
  String toString() =>
      'AisetDoctorReport($document, valid: $valid, applied: $applied, '
      '${issues.length} issues, ${fixes.length} fixes, ${skipped.length} skipped)';
}

// -- planning ----------------------------------------------------------------

/// One annotated issue plus the operation that would carry its repair out: the
/// baseline's `DoctorFix` WITH its internal `operation` field, which planning
/// needs and reporting never shows (`doctor.py:79`).
final class _DoctorPlan {
  const _DoctorPlan(this.issue, this.operation);

  /// The issue as reported.
  final AisetDoctorIssue issue;

  /// The staged operation that would perform the repair.
  final AisetOperation operation;

  /// The class this plan belongs to; a plan never exists without one.
  AisetDoctorFixClass get fixClass => issue.fix!;

  /// The report row of this plan, when the batch applied it.
  AisetDoctorFix toFix() => AisetDoctorFix(
        path: operation.path,
        action: operation.kind.label,
        rule: issue.rule,
        fixClass: fixClass,
        before: issue.before,
        after: issue.after,
      );
}

// -- the classifier ---------------------------------------------------------------

/// The classifier and planner of one diagnosis (design B2).
///
/// It reads the issues OUR validator and resolver produced for the
/// document's own snapshot and decides one annotation per issue, from our
/// rule vocabulary and the descriptor node governing the pointer:
///
/// * `minimum` / `maximum` with a numeric stored value → `clamp` to the bound,
///   when the bound is a value this node type can hold.
/// * `type` with a quoted string literal whose text is an unambiguous value of
///   the declared type → `coerce`. The conversion is exact:
///   an integer travels the canonical integer/BigInt lattice of
///   `docs/grammars.md` §2, never a `double` (the PENDING-A34 collision the
///   baseline's `float()` creates, `SPEC_.md` amendment 38), and a
///   literal outside the interoperable exact range gets no repair at all
///   because the value written would immediately violate `exact_range`.
/// * `undeclared_field` whose parent is an object → `drop_unknown` of the key.
/// * `union` whose closest alternative blames one undeclared key
///   → `drop_unknown` of that key.
/// * everything else, including every warning → `fix: null`.
///
/// [stored] is the document's STORED tree, never the effective one, exactly
/// as the baseline reads `_stored(document)` here (`doctor.py:189`): the
/// values the report shows and the coercion source are the bytes the operator
/// asked about, not a materialized default or a resolved variable. (The
/// ISSUES themselves come from the pipeline's own snapshot analysis,
/// [AisetService._adoptRead]'s resolution + constraint walk —
/// the same analysis `load` reports and the baseline's
/// `_analyze` runs.)
List<AisetDoctorIssue> _doctorAnnotate({
  required List<AisetIssue> issues,
  required AisetDocumentRegistration registration,
  required Object? stored,
  Json5Document? document,
}) {
  final out = <AisetDoctorIssue>[];
  for (final issue in issues) {
    var annotated = AisetDoctorIssue(
      path: issue.path,
      rule: issue.rule,
      message: issue.message,
      severity: issue.severity,
      fix: null,
    );
    // A position with a secret, read-only or `const` ancestor gets no class and
    // no values AT ALL. A repair reports `before`/`after`, so classifying such a
    // position would put the value into the report even when the delegated write
    // refuses the repair; the doctor therefore stops one level earlier
    // (design B4, the baseline's `_blocked`, `doctor.py:465`). A warning is never
    // a repair target either.
    if (issue.severity != AisetSeverity.error || _doctorBlocked(registration, issue.path)) {
      out.add(annotated);
      continue;
    }
    final node = _doctorNodeAt(registration, issue.path);
    switch (issue.rule) {
      case 'required':
        // A required node cannot declare a default — the descriptor grammar
        // refuses it, because "required" means "present in the file" — so
        // there is nothing to add and a human must choose the value. The
        // baseline's own words.
        annotated = _doctorWithSuggestion(
            annotated, 'required with no default; a value must be chosen');
      case 'minimum':
      case 'maximum':
        {
          final bound = issue.rule == 'minimum' ? node?.minimum : node?.maximum;
          final value = _doctorStoredAt(stored, issue.path);
          final clamped = _doctorClamped(value: value, bound: bound);
          if (clamped != null) {
            annotated = _doctorWithRepair(annotated,
                fix: AisetDoctorFixClass.clamp, before: value, after: clamped);
          }
        }
      case 'type':
        {
          final value = _doctorStoredAt(stored, issue.path);
          final coerced = _doctorCoerced(
              value: value, node: node, pointer: issue.path, document: document);
          if (coerced != null) {
            annotated = _doctorWithRepair(annotated,
                fix: AisetDoctorFixClass.coerce, before: value, after: coerced);
          }
        }
      case 'union':
        {
          final key = _doctorUnionUndeclaredKey(issue, registration, stored, node);
          if (key != null) {
            annotated = _doctorWithRepair(annotated,
                fix: AisetDoctorFixClass.dropUnknown,
                target: '${issue.path}/${escapeToken(key)}');
          }
        }
      case 'undeclared_field':
        {
          if (!_doctorDroppable(registration, issue.path)) break;
          annotated = _doctorWithRepair(annotated, fix: AisetDoctorFixClass.dropUnknown);
          final (:parentPointer, :token) = splitPointer(issue.path);
          final hint = _doctorRenameHint(registration, parentPointer, token);
          if (hint != null) annotated = _doctorWithSuggestion(annotated, hint);
        }
      default:
        // `const`, `enum`, `pattern`, a length or count bound, the
        // resolution rules (`unresolved_template`, `env_conversion`,
        // `env_not_allowed`), `parse`, the resource limits and every rule the
        // doctor does not know: report-only, with no class and no values.
        break;
    }
    out.add(annotated);
  }
  return out;
}

/// The plans of the annotated issues, one per `(class, path)` pair as the baseline
/// de-duplicates them (`doctor.py:384` `_plans`): a clamp or coerce plans a `set`
/// of its computed value, an unknown key plans a `drop` of
/// `fixPath ?? path`.
List<_DoctorPlan> _doctorPlans(List<AisetDoctorIssue> issues) {
  final plans = <_DoctorPlan>[];
  final seen = <String>{};
  for (final issue in issues) {
    final fix = issue.fix;
    if (fix == null) continue;
    if (!seen.add('${fix.label}|${issue.path}')) continue;
    if (fix == AisetDoctorFixClass.dropUnknown) {
      plans.add(_DoctorPlan(
        issue,
        AisetOperation(kind: AisetOperationKind.drop, path: issue.repairTarget),
      ));
      continue;
    }
    plans.add(_DoctorPlan(
      issue,
      AisetOperation(
        kind: AisetOperationKind.set,
        path: issue.path,
        valueText: _doctorLiteralSource(issue.after),
      ),
    ));
  }
  return plans;
}

/// The batch order that makes the repairs applicable (`doctor.py:424`
/// `_ordered_operations`): every `set` first, in plan order, then every `drop` in
/// the DESCENDING order of its removal key — children before parents, higher array
/// indices before lower ones — so no early removal shifts a later pointer.
///
/// The reported [AisetDoctorFix] list stays in plan order; this order is
/// purely what makes the one atomic batch land, which is the invariant
/// design B3 pins.
List<AisetOperation> _doctorOrderedOperations(List<_DoctorPlan> plans) {
  final sets = <AisetOperation>[
    for (final plan in plans)
      if (plan.operation.kind == AisetOperationKind.set) plan.operation
  ];
  // Dart's List.sort is NOT stable, and two same-container key drops
  // compare EQUAL under the removal key. The plan position is therefore the
  // explicit tie-breaker, which reproduces the baseline's stable Python
  // sort exactly (equal keys keep their plan order).
  final drops = <({AisetOperation operation, int planPosition})>[];
  for (var position = 0; position < plans.length; position++) {
    if (plans[position].operation.kind == AisetOperationKind.drop) {
      drops.add((operation: plans[position].operation, planPosition: position));
    }
  }
  drops.sort((a, b) {
    final byKey = _doctorCompareTokens(
        _doctorRemovalKey(b.operation.path), _doctorRemovalKey(a.operation.path));
    return byKey != 0 ? byKey : a.planPosition.compareTo(b.planPosition);
  });
  return <AisetOperation>[
    ...sets,
    for (final drop in drops) drop.operation,
  ];
}

/// The ordering key of one removal (`doctor.py:440` `_removal_key`): the depth of
/// the pointer, then its tokens, with a non-numeric token ordered as `-1` so
/// it precedes every index of the same container.
List<int> _doctorRemovalKey(String pointer) {
  final tokens = parsePointer(pointer);
  return <int>[
    tokens.length,
    for (final token in tokens)
      if (isIndexToken(token)) indexValue(token) ?? -1 else -1,
  ];
}

/// Element-wise comparison of two removal keys, shorter-prefix first, then by
/// length — the same total order Python's tuple comparison gives the baseline.
int _doctorCompareTokens(List<int> left, List<int> right) {
  final shared = left.length < right.length ? left.length : right.length;
  for (var index = 0; index < shared; index++) {
    final byElement = left[index].compareTo(right[index]);
    if (byElement != 0) return byElement;
  }
  return left.length.compareTo(right.length);
}

// -- the classifier's helpers --------------------------------------------------------

/// Whether [value] is a number, and never a bool (`docs/grammars.md` §2).
bool _doctorIsNumber(Object? value) =>
    value is int || value is BigInt || (value is double && value.isFinite);

/// The value a clamp would write, or `null` when no clamp is honest.
///
/// * no bound, or a stored value that is not a number → nothing to clamp.
/// * an integral bound: it is the answer for a number that violates
///   the bound, PROVIDED the bound is a value a settings document can
///   hold exactly ([withinExactRange] of `docs/grammars.md` §2). A bound
///   outside it would produce a candidate the same
///   validator rejects under `exact_range`, so the doctor reports the
///   violation instead of trading it for another (amendment 25).
/// * a fractional bound (e.g. `maximum: 2.5`): it is the answer for a
///   fractional stored value only. Writing it into an `int` node would
///   create a NEW type violation, so the doctor reports the issue instead of
///   inventing a rounded number the descriptor never declared.
Object? _doctorClamped({required Object? value, required Object? bound}) {
  if (bound == null || !_doctorIsNumber(value)) return null;
  if (!isIntegralValue(bound)) return value is double ? bound : null;
  if (!withinExactRange(bound)) return null;
  return _doctorIsNumber(value) ? bound : null;
}

/// The JSON5 source text of a scalar repair value: a number as
/// its literal, a boolean as `true`/`false`.
///
/// [value] is one of the values the doctor plans — a bound, a coerced
/// `int`/`BigInt`/`double`, a coerced boolean — never a string, a container
/// or a placeholder. A `double` renders through `toString()`; that is
/// not a loss the doctor introduces, because the stored value it replaced is
/// already that same `double`.
String _doctorLiteralSource(Object? value) => switch (value) {
      final bool flag => flag ? 'true' : 'false',
      final int number => '$number',
      final BigInt number => '$number',
      final double number => '$number',
      _ => throw StateError('the doctor plans no literal for ${value.runtimeType}'),
    };

/// The literal text of the source at [pointer] with its surrounding quotes
/// removed, or `null` when the node is not a quoted string.
///
/// This is the baseline's check of the first character of the node's source
/// (`doctor.py:521`): a value that is already an unquoted literal is not a
/// coercion source, and neither is a placeholder. It
/// answers `null` for the root pointer, which has no key of its own to repair.
String? _doctorQuotedSource(Json5Document? document, String pointer) {
  if (document == null || pointer.isEmpty) return null;
  final ValueNode? node;
  try {
    node = document.find(pointer);
  } on Json5SourceException {
    return null;
  }
  if (node is! StringNode) return null;
  final slice = document.sliceOf(node);
  if (slice.length < 2) return null;
  final quote = slice[0];
  if (quote != '"' && quote != "'") return null;
  if (slice[slice.length - 1] != quote) return null;
  return slice.substring(1, slice.length - 1);
}

/// The value a coercion would write for a quoted string, or `null` when a human
/// must decide (design B2's `_coerce` equivalence).
///
/// The refusals, in order:
/// * not a string, or a string holding a `${` placeholder — nothing to convert;
/// * no node governs the pointer, so no declared type to convert to;
/// * the source at the pointer is not a quoted string literal — the file already
///   holds a literal of another shape, and the type report came from a
///   resolution the doctor must not second-guess;
/// * `int`: only an exact integer literal, read on the canonical
///   integer/BigInt lattice (`BigInt.tryParse`, never a `double` round-trip);
/// * `number`: an integer literal on the same lattice, otherwise a decimal or
///   exponent literal that a `double` names finitely. `docs/grammars.md` §2 fixes
///   the interoperable exact range, and the validator enforces it as
///   `exact_range`, so an integer beyond `±(2^53 − 1)` gets NO repair: writing it
///   would leave the document invalid in a new way, and the doctor does not
///   offer a repair it would then have to refuse;
/// * `bool`: exactly the literals `true` and `false` — the baseline's own
///   two cases (surrounding whitespace is tolerated by the numeric
///   parsers, as it is by the baseline's `text.strip()`, and never
///   changes what the repaired literal means);
/// * any other declared type: no coercion is defined for it.
Object? _doctorCoerced({
  required Object? value,
  required DescriptorNode? node,
  required String pointer,
  required Json5Document? document,
}) {
  if (value is! String) return null;
  if (value.contains(r'${')) return null;
  if (node == null) return null;
  if (_doctorQuotedSource(document, pointer) == null) return null;
  switch (node.type) {
    case 'int':
      return _doctorExactInteger(value);
    case 'number':
      return _doctorExactNumber(value);
    case 'bool':
      if (value == 'true') return true;
      if (value == 'false') return false;
      return null;
    default:
      return null;
  }
}

/// The exact integer a quoted [text] names, or `null`: an optional sign and
/// decimal digits only, and inside the interoperable exact range
/// (`withinExactRange`, `docs/grammars.md` §2.1) so that every party to the
/// document can hold the repaired value. No `double` is involved
/// at any point, which is the whole PENDING-A34 correction.
int? _doctorExactInteger(String text) {
  final exact = BigInt.tryParse(text);
  if (exact == null) return null;
  if (!withinExactRange(exact)) return null;
  return exact.toInt();
}

/// The exact numeric value a quoted [text] names for a `number` node: the
/// integer form when it is one, otherwise a finite `double`.
///
/// A `double` is what our own JSON5 parser yields for such a literal,
/// so the coercion writes the value the file already means rather than a
/// re-reading of it. An integer outside the exact range is refused by
/// [_doctorExactInteger] and is NOT widened to a `double` here: that
/// collision is precisely the defect this surface corrects.
///
/// A literal that only a `double` names is refused when its
/// value is a WHOLE number outside the interoperable exact range
/// (`withinExactRange`): `SPEC_.md` "Compatibility sync with aiset 0.1.1:
/// adopted engine semantics" (decision D-2) makes `exact_range` apply to an
/// integer-valued `number` as well as to an `int`, so offering `1e20` for a
/// `number` node would be offering a candidate the same validator refuses. A
/// genuinely fractional double stays repairable — that value has no exact
/// integer form for the rule to speak about.
Object? _doctorExactNumber(String text) {
  final exact = _doctorExactInteger(text);
  if (exact != null) return exact;
  if (BigInt.tryParse(text) != null) return null; // exact range refused, never widened
  final asDouble = double.tryParse(text);
  if (asDouble == null || !asDouble.isFinite) return null;
  // Only a whole number has an exact integer form for the range
  // rule to speak about; a fraction stays repairable.
  if (isIntegralValue(asDouble) && !withinExactRange(asDouble)) return null;
  return asDouble;
}

/// The single undeclared key a union violation blames, or `null` when no drop
/// answers it.
///
/// Our validator's union message names the closest alternative's first issues
/// as `(<rule>: <message>; …)` (`_validateUnion` in `validator/validate.dart`), so
/// `undeclared_field` inside that detail is the signal the baseline's
/// `_union_undeclared_key` regex looks for. Because our message carries no
/// key NAME (validator messages never carry values or keys, `SPEC.md`
/// amendment 26), the key itself is read where it actually lives: the first
/// stored child of [stored] at the union pointer that no alternative of the
/// union declares — the same question the union walk asked when it produced
/// the violation.
///
/// The target must be a key the descriptor does not declare AT ALL
/// (`_doctorNodeAt` answers `null`) under a union whose alternatives declare no
/// `secret` or `read_only` shape, and it must be a container the `drop`
/// authorization accepts. A union with a read-only or fixed alternative
/// blocks the drop (the baseline's `_union_blocked`), and the `union` node being
/// secret does NOT: the undeclared key is not part of that subtree, and the
/// delegated write still asks for `settings_edit_secret` before touching a
/// secret-bearing union (design B4).
String? _doctorUnionUndeclaredKey(
  AisetIssue issue,
  AisetDocumentRegistration registration,
  Object? stored,
  DescriptorNode? node,
) {
  if (node == null || node.type != 'union') return null;
  if (!issue.message.contains('undeclared_field:')) return null;
  final options = node.optionNodes ?? const <DescriptorNode>[];
  if (options.any((option) => option.readOnly || option.hasConst)) return null;
  final value = _doctorStoredAt(stored, issue.path);
  if (!isObjectValue(value)) return null;
  final map = (value! as Map<Object?, Object?>).cast<Object?, Object?>();
  for (final key in map.keys.map((name) => '$name')) {
    // `nodeAt` descends into every alternative's children, so a
    // non-null answer means SOME alternative declares the key and the drop
    // would delete declared data.
    if (registration.descriptor.nodeAt('${issue.path}/${escapeToken(key)}') != null) {
      continue;
    }
    return key;
  }
  return null;
}

/// Whether the key at [pointer] is a position `drop` can address: an
/// undeclared child of an OBJECT (or of a union, which the `union` rule
/// addresses through its own repair pointer).
///
/// The validator's `undeclared_path` rule is a DIFFERENT report and stays
/// report-only, so the doctor never drops something the pipeline's `drop`
/// authorization would veto — which would otherwise stop the whole atomic batch
/// the baseline would have applied.
bool _doctorDroppable(AisetDocumentRegistration registration, String pointer) {
  if (pointer.isEmpty) return false;
  final parent = parentPointerText(pointer);
  if (parent.isEmpty) {
    // The key's container is then the document root, which the
    // descriptor always declares as an object.
    return registration.descriptor.root.type == 'object';
  }
  final parentNode = registration.descriptor.nodeAt(parent);
  if (parentNode == null) return false;
  if (parentNode.type == 'object') return true;
  if (parentNode.type == 'union') return true;
  // An item of an array whose element node is an object: the dynamic key of a
  // per-item object is droppable through the item pointer.
  final item = parentNode.itemNode;
  return parentNode.type == 'array' &&
      (item?.type == 'object' || item?.type == 'union');
}

/// Whether [pointer], or any position above it, is one the doctor must not
/// classify: a `secret`, `read_only` or `const` node (the baseline's `_blocked`,
/// `doctor.py:465`).
///
/// The chain is walked from the root down with the ONE governing-node resolution
/// every SEC-01 surface asks — the declared node, or an undeclared/dynamic key's
/// parent's governance (the one `key_pattern` predicate of D-1; `SPEC.md` §5) —
/// so a position is never secret to the doctor and open to
/// a read surface (`SPEC.md` SEC-01).
/// Because `secret` and `read_only` are inherited by the descriptor compiler, the
/// ancestor walk is a second, cheap guard rather than the mechanism.
bool _doctorBlocked(AisetDocumentRegistration registration, String pointer) {
  for (final prefix in pointerPrefixes(pointer)) {
    final node = _doctorNodeAt(registration, prefix);
    if (node != null && (node.secret || node.readOnly || node.hasConst)) return true;
  }
  return false;
}

/// The node answerable for [pointer]: its declared node, or — for a position the
/// pointer lookup does not resolve, such as an undeclared key — the parent's
/// governance. This is deliberately the same resolution
/// [AisetService._governingNode] applies to a read surface.
DescriptorNode? _doctorNodeAt(AisetDocumentRegistration registration, String pointer) =>
    registration.descriptor.nodeAt(pointer) ??
    (pointer.isEmpty ? null : registration.descriptor.nodeAt(parentPointerText(pointer)));

/// The stored value at [pointer], or `null` when the position holds
/// nothing. Unlike [lookupStored] the doctor needs no missing marker: an absent
/// value is `null` for every rule it consults.
Object? _doctorStoredAt(Object? stored, String pointer) {
  final value = lookupStored(stored, pointer);
  return isMissing(value) ? null : value;
}

/// The declared sibling key [token] most resembles, in the baseline's words
/// (`doctor.py:563` `_rename_hint`): the closest name among the parent's declared
/// children and its `key_enum`, within [_doctorMaxEditDistance], or `null` when
/// nothing is a near miss. A suggestion quotes descriptor metadata and never a
/// document value.
String? _doctorRenameHint(
    AisetDocumentRegistration registration, String parentPointer, String token) {
  final node = _doctorNodeAt(registration, parentPointer);
  if (node == null) return null;
  final candidates = <String>{...?node.children?.keys, ...?node.keyEnum};
  var bestDistance = -1;
  String? bestName;
  for (final candidate in candidates) {
    final distance = _doctorEditDistance(token, candidate);
    if (distance <= _doctorMaxEditDistance && (bestDistance < 0 || distance < bestDistance)) {
      bestDistance = distance;
      bestName = candidate;
    }
  }
  if (bestName == null) return null;
  return 'did you mean \'$bestName\'? (rename it instead of deleting)';
}

/// How many edits apart a typo may be and still earn a rename hint
/// (`doctor.py:48` `MAX_EDIT_DISTANCE`).
const int _doctorMaxEditDistance = 2;

/// Levenshtein distance between two key names (`doctor.py:580` `_edit_distance`),
/// bounded in practice by short keys. Code points, not UTF-16 units, so a
/// non-BMP key compares the same on every platform.
int _doctorEditDistance(String left, String right) {
  if (left == right) return 0;
  final a = left.runes.toList();
  final b = right.runes.toList();
  var previous = List<int>.generate(b.length + 1, (index) => index);
  for (var i = 1; i <= a.length; i++) {
    final current = <int>[i];
    for (var j = 1; j <= b.length; j++) {
      current.add(<int>[
        previous[j] + 1,
        current[j - 1] + 1,
        previous[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1),
      ].reduce((x, y) => x < y ? x : y));
    }
    previous = current;
  }
  return previous.last;
}

/// A copy of [issue] that names the repair [fix], with the values the report shows
/// and the optional repair pointer the classifier resolved.
AisetDoctorIssue _doctorWithRepair(
  AisetDoctorIssue issue, {
  required AisetDoctorFixClass fix,
  String? target,
  Object? before,
  Object? after,
}) =>
    AisetDoctorIssue(
      path: issue.path,
      rule: issue.rule,
      message: issue.message,
      severity: issue.severity,
      fix: fix,
      line: issue.line,
      column: issue.column,
      suggestion: issue.suggestion,
      fixPath: target,
      hasValues: true,
      before: before,
      after: after,
      resolved: issue.resolved,
    );

/// A copy of [issue] carrying [suggestion].
AisetDoctorIssue _doctorWithSuggestion(AisetDoctorIssue issue, String suggestion) =>
    AisetDoctorIssue(
      path: issue.path,
      rule: issue.rule,
      message: issue.message,
      severity: issue.severity,
      fix: issue.fix,
      line: issue.line,
      column: issue.column,
      suggestion: suggestion,
      fixPath: issue.fixPath,
      hasValues: issue.hasValues,
      before: issue.before,
      after: issue.after,
      resolved: issue.resolved,
    );

/// A copy of [issue] with `resolved: true`.
AisetDoctorIssue _doctorResolved(AisetDoctorIssue issue) => AisetDoctorIssue(
      path: issue.path,
      rule: issue.rule,
      message: issue.message,
      severity: issue.severity,
      fix: issue.fix,
      line: issue.line,
      column: issue.column,
      suggestion: issue.suggestion,
      fixPath: issue.fixPath,
      hasValues: issue.hasValues,
      before: issue.before,
      after: issue.after,
      resolved: true,
    );

// -- the DOC-01 gate -------------------------------------------------------------

/// Why the requested batch may not be attempted, or `null` when it repairs the
/// document FULLY.
///
/// DOC-01 says the doctor does not save a partially repaired invalid candidate.
/// That composes with the amendment-8 batch rather than repeating it: the batch
/// is one atomic conditional write, AND the doctor asks first whether the whole
/// requested repair would leave nothing blocking. So a clamp-able issue sitting
/// next to a report-only error produces no write at all instead of a document
/// that is still invalid in a different way.
///
/// The answer is produced by [buildCandidate] — the SAME candidate,
/// resolver, validator, preservation and per-operation authorization
/// code the delegated write runs — with the CALLER's principal,
/// so:
///
/// * the doctor cannot call a document repairable with one rule set and then
///   be refused by the pipeline for another;
/// * a repair under a secret subtree the principal may not edit is reported here
///   with the pipeline's OWN `Path '<pointer>' is a secret subtree` message
///   (design B4: the secret posture stays where it already lives, in
///   `authorization.dart`, and the doctor adds no second gate);
/// * a repair the pipeline could not carry out at all (a veto,
///   a fixed child, a read-only node) is reported with that refusal's
///   message rather than attempted and rolled back.
///
/// A preservation conflict and a refused batch are
/// named as the would-be violation, because for the doctor's purpose
/// they are the reason nothing may be written.
String? _doctorStillInvalidReason({
  required String sourceText,
  required List<AisetOperation> operations,
  required AisetDocumentRegistration registration,
  required Principal principal,
  required Limits limits,
}) {
  final outcome = buildCandidate(
    text: sourceText,
    operations: operations,
    registration: registration,
    principal: principal,
    limits: limits,
  );
  final failure = outcome.failure;
  if (failure != null) return failure.message;
  final blocking = <AisetIssue>[
    ...outcome.issues.errors,
    if (outcome.hasPreservationConflict)
      AisetIssue(
        rule: 'comment_preservation',
        path: outcome.preservationConflict!,
        message: 'The candidate cannot preserve the comments of the source it edits',
      ),
  ];
  if (blocking.isEmpty) return null;
  final labels = <String>{
    for (final issue in blocking)
      '${issue.path.isEmpty ? '/' : issue.path} [${issue.rule}]',
  }.toList()
    ..sort();
  return 'the document would still be invalid: ${labels.join(', ')}';
}
