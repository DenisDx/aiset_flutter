/// The `host_api` host contract of `SPEC.md` amendment 10: the
/// interface the HOST implements, over its own storage.
///
/// Amendment 10 fixes the semantics and lets the names be settled at
/// API review; these are that first naming, kept as close to
/// the amendment's wording as the amendment-10 shape allows. The
/// amendment's minimal contract is:
///
/// ```dart
/// abstract interface class AisetHostStorage {
///   Future<AisetStoredDocument> read();
///   Future<AisetCommitResult> compareAndSwap(
///       {required String expectedRevision, required String sourceText});
///   AisetStorageCapabilities get capabilities;
/// }
/// ```
///
/// This interface keeps all three members with that spelling, and
/// widens only where the amendment's OWN mandatory semantics require
/// it:
///
/// * [read] does not return a bare [AisetStoredDocument], because amendment 11
///   makes "absent, invalid, forbidden and unavailable FOUR different
///   results". A single document type cannot carry that separation —
///   a nullable document would conflate absent and broken, which is
///   exactly the defect class STO-05 forbids — so [read] answers the
///   sealed [AisetHostReadResult] with one variant per outcome.
/// * The write members answer the sealed
///   [AisetHostCommitOutcome] / [AisetHostCreateOutcome] instead of the port's
///   [AisetCommitResult], because the host reports only what its
///   own write did; the adapter-level fields of the port result
///   (the pipeline [CommitReport], the bridge's `detail` prose) are
///   filled in by `AisetHostBridgeStorage` and must not be invented by a
///   host. The four outcomes the amendment names for
///   `AisetCommitResult` — committed, revision conflict, rejected and
///   uncertain — are exactly the four variants of
///   [AisetHostCommitOutcome].
/// * [createIfAbsent] carries the initial create of amendment 11
///   ("Initial create uses create-if-absent"; the port member
///   `AisetStorage.createIfAbsent` it feeds is the 2E-b2 decision).
///   Because Dart gives no inherited body to a plain `implements` of an
///   interface, the "optional" create is real through the
///   [AisetHostOptionalCreate] mixin: a host without an atomic create
///   composes it in and gets the honest
///   [AisetHostCreateUnsupported] refusal; the bridge surfaces that
///   refusal and never emulates the create.
///
/// What the host MUST NOT do (amendment 10), and what follows
/// from it for the numbers the host returns:
///
/// * The host MUST NOT reimplement the parser, the descriptor validation, the
///   staged editor or the AI tool loop; it stores and
///   returns the source text it is given.
/// * A revision token is a token. The library computes revisions over
///   the stored bytes and passes the current one back as
///   `expectedRevision`; a host MAY generate its own tokens (ETags,
///   row versions, generation counters) as long as a token identifies exactly
///   one stored representation and stops matching when the
///   content changes. The bridge never parses a token and never
///   invents one.
/// * Secret physical paths are not added to UI or AI metadata
///   automatically (`SPEC.md` amendment 10): the metadata of
///   [AisetHostReadPresent] is the host's document label, not the
///   host's storage internals.
library;

import 'package:aiset_core/aiset_core.dart';

/// The minimal `host_api` contract of `SPEC.md` amendment 10, in Dart form.
///
/// The host passes an IMPLEMENTATION of this interface to the
/// bootstrap (`AisetBootstrapSourceHostApi` in `aiset_core`): the
/// library receives an adapter OBJECT, never JSON containing
/// executable code (amendment 11). The object's concurrency guarantees are
/// what they are and are READ FROM the host through
/// [capabilities]; the bridge defaults nothing to true.
abstract interface class AisetHostStorage {
  /// The declared guarantees of the host's storage.
  ///
  /// The host fills in EVERY flag (the constructor has no
  /// default for any of them): `conditionalWrite` and
  /// `crossContextConcurrency` say what the host's place really
  /// guarantees, because a `read` plus unconditional write is not a safe
  /// concurrent write (`SPEC.md` amendment 10), and
  /// `backup`/`history`/`loadLkg`/`changeNotifications` say what the host
  /// offers beyond the document itself — a host backend without a
  /// backup gets no LKG promise from a local non-authoritative cache
  /// (amendment 11). [AisetStorageCapabilities.mode] is ignored by the
  /// bridge (the mode is `host_api` by definition, whatever the host
  /// wrote there) and everything else is taken verbatim.
  AisetStorageCapabilities get capabilities;

  /// Reads the host's current document.
  ///
  /// One of the five outcomes of [AisetHostReadResult], and the host MUST
  /// pick the honest one: [AisetHostReadAbsent] means the host's place
  /// confirms that NOTHING is stored there. A host that cannot tell
  /// — a timeout, an internal error, a backend whose state it does not
  /// know — answers [AisetHostReadFailure], never
  /// [AisetHostReadAbsent]: absence is the one answer that can license a
  /// first-run seed, and a wrong one of those destroys a document
  /// (`SPEC.md` amendment 11, STO-05).
  ///
  /// As a last resort this method may throw [AisetFailure] —
  /// `STORAGE_ERROR` for a broken host backend, `FORBIDDEN` for a denied
  /// access — and the bridge maps the throw the same way it maps the
  /// matching variants. Throwing is a fallback for a host that cannot
  /// structure its failure, not a different class of outcome.
  Future<AisetHostReadResult> read();

  /// Writes [sourceText] only if the host's current revision is still
  /// [expectedRevision] — the conditional save of amendment 10.
  ///
  /// The four outcomes of [AisetHostCommitOutcome] are the amendment's four:
  /// committed, revision conflict, rejected, uncertain. A host whose place
  /// cannot do a conditional write says so through
  /// [capabilities] (`conditionalWrite: false`), and the pipeline's
  /// single-writer gate then refuses writes unless the host
  /// registered the limited mode. A host called on this method anyway
  /// should refuse with [AisetHostCommitRejected] or throw
  /// `UNSUPPORTED_CAPABILITY` rather than perform an unconditional write.
  ///
  /// Throwing an exception after the write may have started (a lost
  /// connection mid-save) is the host's `uncertain`: the bridge maps
  /// it to [AisetCommitStatus.uncertain], never to a silent
  /// success and never to a repeated write (`SPEC.md` amendment 8).
  Future<AisetHostCommitOutcome> compareAndSwap({
    required String expectedRevision,
    required String sourceText,
  });

  /// Stores [sourceText] as the document's initial text only if the host's
  /// place is CONFIRMED absent (`SPEC.md` amendment 11: two launches
  /// must not overwrite each other).
  ///
  /// [AisetHostCreateCommitted] means "it was absent, these bytes are
  /// now stored"; [AisetHostCreateAlreadyExists] means "a document is
  /// already there, nothing was written" with its current revision;
  /// [AisetHostCreateRejected] covers every reason the create did not
  /// happen and will not silently, including a host that cannot tell
  /// whether a document exists — a host that is NOT SURE of absence
  /// refuses here (or composes in [AisetHostOptionalCreate])
  /// and MUST NOT create, because an unconditional create
  /// over an unknown state is the STO-05 overwrite.
  ///
  /// A host whose place cannot do an atomic create applies the
  /// [AisetHostOptionalCreate] mixin (or throws
  /// `UNSUPPORTED_CAPABILITY` itself); the bridge surfaces either as
  /// the honest refusal of a missing capability, never emulated.
  /// A host that DOES implement this MUST make the
  /// existence check and the write one atomic step at the host's
  /// level, or say so through
  /// [AisetStorageCapabilities.crossContextConcurrency] and its note.
  Future<AisetHostCreateOutcome> createIfAbsent(String sourceText);
}

/// The honest default for [AisetHostStorage.createIfAbsent],
/// for a host that composes it in:
///
/// ```dart
/// class MyVault extends Object
///     with AisetHostOptionalCreate
///     implements AisetHostStorage { … }
/// ```
///
/// Dart gives no inherited body to a plain `implements` of an
/// interface, so the "optional create" of the amendment is real only
/// through composition: a host WITHOUT an atomic create
/// mixes this in and satisfies the member with the refusal below; a
/// host with one overrides the member with its atomic operation. The
/// refusal is what the bridge turns into the
/// bootstrap's `firstRunBlocked` story — never an emulated
/// read-then-write (the A45 lesson).
mixin AisetHostOptionalCreate {
  /// Refuses the create with the stable
  /// `UNSUPPORTED_CAPABILITY` message.
  Future<AisetHostCreateOutcome> createIfAbsent(String sourceText) async =>
      const AisetHostCreateUnsupported(
        'The host does not provide an atomic create-if-absent for its place; '
        'the initial document must be created by the host through its own '
        'means (SPEC.md amendment 11: seeding needs a confirmed absence)',
      );
}

/// One answer to [AisetHostStorage.read]
/// (`SPEC.md` amendment 11: "An absent document, an invalid source, a
/// forbidden access and a network or storage failure are four different
/// results").
///
/// Sealed: the host implements one of the variants below and the
/// bridge matches on the class, so a new host answer can
/// never compile into an unmapped branch. There is deliberately no
/// nullable "document or null" shape anywhere in this contract — a null
/// cannot tell absence from corruption, and the difference decides
/// whether a seed is allowed.
sealed class AisetHostReadResult {
  /// The union is closed: only the variants below.
  const AisetHostReadResult();
}

/// The host's place holds the document text.
final class AisetHostReadPresent extends AisetHostReadResult {
  /// Reads the document as [text] with the host's current revision
  /// token [revision].
  const AisetHostReadPresent({
    required this.text,
    required this.revision,
    this.metadata = const {},
  });

  /// The stored source text, verbatim. The library parses and validates
  /// it; the host stores it.
  final String text;

  /// The host's opaque token for THIS representation. It is passed back
  /// unchanged as [AisetHostStorage.compareAndSwap]'s `expectedRevision`; the
  /// library never computes, compares or invents one.
  final String revision;

  /// Permitted metadata the host wants surfaced with the document (a label,
  /// a last-modified stamp). Values of secrets never belong here, and a
  /// physical path of a secret file is not added to UI or AI metadata
  /// automatically (`SPEC.md` amendment 10).
  final Map<String, Object?> metadata;

  @override
  String toString() => 'AisetHostReadPresent(@ $revision)';
}

/// Nothing is stored in the host's place — the host CONFIRMS the
/// absence (the file is provably not there, the row provably does not exist).
///
/// This is the ONLY answer that can license a first-run seed, and even
/// then the seed goes through
/// [AisetHostStorage.createIfAbsent], not through a blind write
/// (`SPEC.md` amendment 11, STO-05/STO-06).
final class AisetHostReadAbsent extends AisetHostReadResult {
  /// Confirms absence.
  const AisetHostReadAbsent();

  @override
  String toString() => 'AisetHostReadAbsent()';
}

/// A document IS stored but the host cannot interpret it as its own
/// document (corrupt bytes, an envelope the host cannot decode).
///
/// Invalid is NOT absent (`SPEC.md` amendment 11): a seed must never
/// be written over bytes nobody can read, so the bridge reports
/// this as `STORAGE_ERROR` and the bootstrap's LKG path is the only
/// way forward.
final class AisetHostReadInvalid extends AisetHostReadResult {
  /// Reports the stored-but-uninterpretable document with the host's
  /// [reason] for it.
  const AisetHostReadInvalid({this.reason = ''});

  /// A short, values-free technical reason.
  final String reason;

  @override
  String toString() => 'AisetHostReadInvalid($reason)';
}

/// The host refuses the READ on access grounds — the caller of the
/// bridge may not see this document at the host's level.
final class AisetHostReadForbidden extends AisetHostReadResult {
  /// Refuses the read with the host's [reason].
  const AisetHostReadForbidden({this.reason = ''});

  /// A short, values-free technical reason.
  final String reason;

  @override
  String toString() => 'AisetHostReadForbidden($reason)';
}

/// The host's storage FAILED — unreachable, timed out, internally broken,
/// or in a state the host cannot classify.
///
/// Unavailability is not absence (`SPEC.md` amendment 11, STO-05):
/// the bridge reports `STORAGE_ERROR`, and the bootstrap must never seed on
/// this answer. A host that cannot tell absence from corruption belongs
/// here, not in [AisetHostReadAbsent].
final class AisetHostReadFailure extends AisetHostReadResult {
  /// Reports a failed read with the host's [reason].
  const AisetHostReadFailure({this.reason = ''});

  /// A short, values-free technical reason.
  final String reason;

  @override
  String toString() => 'AisetHostReadFailure($reason)';
}

/// One answer to [AisetHostStorage.compareAndSwap] — the four outcomes
/// amendment 10 gives `AisetCommitResult`: committed, revision conflict,
/// rejected, uncertain.
sealed class AisetHostCommitOutcome {
  /// The union is closed: only the variants below.
  const AisetHostCommitOutcome();
}

/// The host stored the text: the condition matched and the write is
/// confirmed done.
final class AisetHostCommitCommitted extends AisetHostCommitOutcome {
  /// Reports the commit with the host's revision token [revision]
  /// for the new representation.
  const AisetHostCommitCommitted({this.revision});

  /// The host's token for the just-written representation. A host
  /// that mints a fresh token per save SHOULD report it; the bridge then
  /// hands it to the pipeline as the new current revision. A host that
  /// cannot report it leaves `null`, and the bridge re-reads nothing and
  /// claims nothing — the next [AisetHostStorage.read] establishes the state.
  final String? revision;

  @override
  String toString() => 'AisetHostCommitCommitted(${revision ?? '<no token>'})';
}

/// The host's current representation is no longer
/// [AisetHostStorage.compareAndSwap]'s `expectedRevision`, so nothing was
/// written.
final class AisetHostCommitConflict extends AisetHostCommitOutcome {
  /// Reports the conflict, optionally naming the host's current token as
  /// [currentRevision] so the caller can rebase without another read.
  const AisetHostCommitConflict({this.currentRevision});

  /// The host's current revision token, when it discloses one.
  final String? currentRevision;

  @override
  String toString() =>
      'AisetHostCommitConflict(${currentRevision ?? '<withheld>'})';
}

/// The host refused the write on its own policy or capacity grounds
/// (read-only place, quota, validation the HOST owns). Nothing was
/// written.
final class AisetHostCommitRejected extends AisetHostCommitOutcome {
  /// Refuses with the host's [reason].
  const AisetHostCommitRejected({this.reason = ''});

  /// A short, values-free technical reason.
  final String reason;

  @override
  String toString() => 'AisetHostCommitRejected($reason)';
}

/// The host cannot tell whether the write landed — the request
/// timed out, the connection died mid-save, the host does not know.
///
/// This is the amendment-8 indeterminate class: the caller re-reads the
/// state, the library never repeats the write
/// (`SPEC.md` amendments 8 and 10).
final class AisetHostCommitUncertain extends AisetHostCommitOutcome {
  /// Reports the uncertainty with the host's [reason].
  const AisetHostCommitUncertain({this.reason = ''});

  /// A short, values-free technical reason.
  final String reason;

  @override
  String toString() => 'AisetHostCommitUncertain($reason)';
}

/// One answer to [AisetHostStorage.createIfAbsent].
sealed class AisetHostCreateOutcome {
  /// The union is closed: only the variants below.
  const AisetHostCreateOutcome();
}

/// The host's place was absent, and these bytes are now stored there —
/// the check and the create were one step at the host's level.
final class AisetHostCreateCommitted extends AisetHostCreateOutcome {
  /// Reports the created document with the host's token [revision] for it.
  const AisetHostCreateCommitted({this.revision});

  /// The host's token for the new representation, when it reports one.
  final String? revision;

  @override
  String toString() => 'AisetHostCreateCommitted(${revision ?? '<no token>'})';
}

/// A document is already stored in the host's place; the create wrote
/// nothing. This is convergence, not failure: the port's answer
/// is [AisetCommitStatus.alreadyExists] and two racing first launches
/// adopt the winner (`SPEC.md` amendment 11).
final class AisetHostCreateAlreadyExists extends AisetHostCreateOutcome {
  /// Reports the existing document, optionally with its current token as
  /// [currentRevision].
  const AisetHostCreateAlreadyExists({this.currentRevision});

  /// The host's current revision token, when it discloses one.
  final String? currentRevision;

  @override
  String toString() =>
      'AisetHostCreateAlreadyExists(${currentRevision ?? '<withheld>'})';
}

/// The host refused the create — a policy or capacity refusal, OR a host
/// that cannot confirm the absence the create would need.
/// Nothing was written.
final class AisetHostCreateRejected extends AisetHostCreateOutcome {
  /// Refuses with the host's [reason].
  const AisetHostCreateRejected({this.reason = ''});

  /// A short, values-free technical reason.
  final String reason;

  @override
  String toString() => 'AisetHostCreateRejected($reason)';
}

/// The host cannot tell whether the create landed (the same indeterminate
/// class as [AisetHostCommitUncertain]; the caller re-reads and never repeats
/// the create blindly).
final class AisetHostCreateUncertain extends AisetHostCreateOutcome {
  /// Reports the uncertainty with the host's [reason].
  const AisetHostCreateUncertain({this.reason = ''});

  /// A short, values-free technical reason.
  final String reason;

  @override
  String toString() => 'AisetHostCreateUncertain($reason)';
}

/// The host does not offer [AisetHostStorage.createIfAbsent] at all — the
/// value the interface's default implementation answers with.
///
/// The bridge surfaces it as an `UNSUPPORTED_CAPABILITY`
/// refusal of the create ([AisetCommitStatus.rejected] with the code named in
/// the detail), which the bootstrap then reports as
/// `first-run creation must be done out of band` — the honest story the
/// `aiset_service` profile of `aiset_remote` established for a backend
/// whose API cannot express a create. It is never emulated with a blind
/// write (A45's lesson, applied to host mode).
final class AisetHostCreateUnsupported extends AisetHostCreateOutcome {
  /// Reports the missing capability with the host's [reason].
  const AisetHostCreateUnsupported(this.reason);

  /// A short, values-free technical reason.
  final String reason;

  @override
  String toString() => 'AisetHostCreateUnsupported($reason)';
}
