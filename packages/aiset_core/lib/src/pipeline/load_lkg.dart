part of 'pipeline.dart';

/// The storage owner's last-known-good command: the seam
/// [AisetService.loadLkg] invokes and the same seam the bootstrap's
/// automatic fallback consults (`SPEC.md` amendment 11: "load and
/// `loadLkg` are separate calls").
///
/// This is a local alias of the same-shape typedef
/// `AisetLastKnownGoodLoader` declared in `src/bootstrap/params.dart`.
/// The alias exists because the dependency direction forbids
/// the reference in this direction: the bootstrap library imports this
/// one (`src/bootstrap/bootstrap.dart` imports
/// `../pipeline/pipeline.dart`), so a pipeline part importing the
/// bootstrap typedef would make the two libraries circular.
/// The two typedefs are aliases of the identical function type
/// `Future<AisetStoredDocument> Function()`, so a seam wired for one is
/// assignable to the other, and the host-facing rule is the
/// same as the original's: the core cannot name the owner's
/// adapter type — the native-file chain's `loadLkg`
/// lives in `aiset_storage_io` and the `aiset_service` profile's LKG
/// load in `aiset_remote`, both a circular package dependency away —
/// so the app wires the seam from the adapter it chose, and
/// [AisetStorageCapabilities.loadLkg] says whether consulting it
/// is a promise or a lie.
typedef AisetLastKnownGoodLoader = Future<AisetStoredDocument> Function();

/// The five outcome classes of one [AisetService.loadLkg] answer,
/// kept distinct as `SPEC.md` amendment 11's backup/LKG rule demands
/// (the mandatory `loadLkg` operation of amendment 14; LKG-01).
///
/// A missing capability is reported as missing
/// ([AisetLoadLkgOutcome.unavailable]) and never imitated by an empty
/// success; "the chain has no slots at all" ([AisetLoadLkgOutcome.absent])
/// is distinct from "a slot existed but none passes validity"
/// ([AisetLoadLkgOutcome.allBackupsInvalid], the `NO_VALID_BACKUP`
/// class); and a storage failure is its own answer
/// ([AisetLoadLkgOutcome.storageError]), never a recovery.
enum AisetLoadLkgOutcome {
  /// A validated last-known-good copy is presented; the
  /// current authoritative source is unchanged.
  recovered('recovered'),

  /// The adapter and the seam are both in place, but the chain
  /// literally holds no slots — the never-written case,
  /// distinct from [allBackupsInvalid].
  absent('absent'),

  /// No fallback exists to consult: the adapter declares no
  /// `load_lkg` capability, or the host wired no seam.
  unavailable('unavailable'),

  /// The seam reported `NO_VALID_BACKUP`, or every candidate it
  /// returned failed this document's own validation.
  allBackupsInvalid('all_backups_invalid'),

  /// The fallback could not be consulted at all: the seam failed outside
  /// its contract, or reported a storage error.
  storageError('storage_error');

  const AisetLoadLkgOutcome(this.label);

  /// The wire spelling.
  final String label;

  /// The outcome named by [label], or `null` for an unknown name.
  static AisetLoadLkgOutcome? tryParse(String label) {
    for (final outcome in AisetLoadLkgOutcome.values) {
      if (outcome.label == label) return outcome;
    }
    return null;
  }

  @override
  String toString() => 'AisetLoadLkgOutcome($label)';
}

/// The read-only answer of [AisetService.loadLkg]: one of the five
/// amendment-11 classes as a value, never an exception across this
/// boundary (the caller-error throws — unknown id, missing
/// permission — come before any of these).
///
/// The recovery is PRESENTED, never installed: LKG-01 and
/// amendment 11 ("a fallback is reported to the host and MUST NOT
/// overwrite an invalid current source") hold because this result
/// commits nothing — the service's cached state and the authoritative
/// source are untouched, and promotion is the separate explicit
/// `rollback` command.
///
/// [toString] and [toMap] name the variant, the revision token and the
/// stable code only — never a source byte and never a configured value
/// (`SPEC.md` amendments 26 and 36, SEC-01 "on every surface").
sealed class AisetLoadLkgResult {
  const AisetLoadLkgResult();

  /// The recovered copy, validated against this document's descriptor,
  /// presented to the host; [lkgRevision] is the adapter's token for
  /// those bytes.
  factory AisetLoadLkgResult.recovered({
    required AisetSnapshot snapshot,
    required String lkgRevision,
  }) => _AisetLoadLkgRecovered(snapshot: snapshot, lkgRevision: lkgRevision);

  /// The chain holds no slots at all; [detail] is pointer-only.
  const factory AisetLoadLkgResult.absent({required String detail}) =
      _AisetLoadLkgAbsent;

  /// No fallback to consult (capability false, or no wired seam);
  /// [detail] names which.
  const factory AisetLoadLkgResult.unavailable({required String detail}) =
      _AisetLoadLkgUnavailable;

  /// No slot passes validity: the seam answered `NO_VALID_BACKUP` or a
  /// candidate failed validation. [failure] carries the
  /// adapter's own answer when it gave one.
  factory AisetLoadLkgResult.allBackupsInvalid({AisetFailure? failure}) =>
      _AisetLoadLkgAllBackupsInvalid(failure: failure);

  /// The fallback could not be consulted: [failure] is the seam's
  /// non-`NO_VALID_BACKUP` answer, or the wrapper of a failure outside
  /// its contract.
  factory AisetLoadLkgResult.storageError({required AisetFailure failure}) =>
      _AisetLoadLkgStorageError(failure: failure);

  /// Which of the five classes this answer is.
  AisetLoadLkgOutcome get outcome;

  /// Whether a validated recovered copy is presented.
  bool get isRecovered => this is _AisetLoadLkgRecovered;

  /// The recovered snapshot, or `null` for every other class. It is
  /// the caller-principal's authorization projection, exactly like the
  /// snapshot [load] hands out (SEC-01, finding R2-03's rule).
  AisetSnapshot? get snapshot => switch (this) {
        _AisetLoadLkgRecovered(:final snapshot) => snapshot,
        _ => null,
      };

  /// The adapter's revision token of the recovered copy, else `null`.
  String? get lkgRevision => switch (this) {
        _AisetLoadLkgRecovered(:final lkgRevision) => lkgRevision,
        _ => null,
      };

  /// The short reason of the [AisetLoadLkgOutcome.absent] and
  /// [AisetLoadLkgOutcome.unavailable] answers; empty elsewhere. Never a
  /// value: the seam's own answer text is adapter diagnostics.
  String get detail => switch (this) {
        _AisetLoadLkgAbsent(:final detail) => detail,
        _AisetLoadLkgUnavailable(:final detail) => detail,
        _ => '',
      };

  /// The failure behind an [AisetLoadLkgOutcome.allBackupsInvalid]
  /// or [AisetLoadLkgOutcome.storageError] answer, else `null`.
  AisetFailure? get failure => switch (this) {
        _AisetLoadLkgAllBackupsInvalid(:final failure) => failure,
        _AisetLoadLkgStorageError(:final failure) => failure,
        _ => null,
      };

  /// The transport-neutral envelope: outcome label, revision
  /// token, stable code and pointer-only detail — never source bytes.
  Map<String, Object?> toMap() => {
        'outcome': outcome.label,
        if (lkgRevision != null) 'lkg_revision': lkgRevision,
        if (failure != null) 'failure': failure!.code,
        if (detail.isNotEmpty) 'detail': detail,
      };

  @override
  String toString() =>
      'AisetLoadLkgResult(${outcome.label}'
      '${lkgRevision == null ? '' : ', $lkgRevision'}'
      '${failure == null ? '' : ', ${failure!.code}'})';
}

final class _AisetLoadLkgRecovered extends AisetLoadLkgResult {
  const _AisetLoadLkgRecovered({required this.snapshot, required this.lkgRevision});

  @override
  final AisetSnapshot snapshot;
  @override
  final String lkgRevision;

  @override
  AisetLoadLkgOutcome get outcome => AisetLoadLkgOutcome.recovered;
}

final class _AisetLoadLkgAbsent extends AisetLoadLkgResult {
  const _AisetLoadLkgAbsent({required this.detail});

  @override
  final String detail;

  @override
  AisetLoadLkgOutcome get outcome => AisetLoadLkgOutcome.absent;
}

final class _AisetLoadLkgUnavailable extends AisetLoadLkgResult {
  const _AisetLoadLkgUnavailable({required this.detail});

  @override
  final String detail;

  @override
  AisetLoadLkgOutcome get outcome => AisetLoadLkgOutcome.unavailable;
}

final class _AisetLoadLkgAllBackupsInvalid extends AisetLoadLkgResult {
  const _AisetLoadLkgAllBackupsInvalid({this.failure});

  @override
  final AisetFailure? failure;

  @override
  AisetLoadLkgOutcome get outcome => AisetLoadLkgOutcome.allBackupsInvalid;
}

final class _AisetLoadLkgStorageError extends AisetLoadLkgResult {
  const _AisetLoadLkgStorageError({required this.failure});

  @override
  final AisetFailure failure;

  @override
  AisetLoadLkgOutcome get outcome => AisetLoadLkgOutcome.storageError;
}

/// The first blocking issue's rule and pointer of a candidate snapshot —
/// never a value (`SPEC.md` amendments 26 and 36). The same
/// reporting rule the bootstrap's LKG path uses
/// (`bootstrap/run.dart`'s own `_firstIssue`); duplicated as a
/// private helper because that function is library-private to the
/// bootstrap and widening it would add product API for nothing.
String _lkgFirstIssue(AisetSnapshot snapshot) {
  for (final issue in snapshot.issues) {
    if (issue.severity == AisetSeverity.error) {
      return '${issue.rule} at ${issue.path.isEmpty ? '<root>' : issue.path}';
    }
  }
  return 'configuration is invalid';
}
