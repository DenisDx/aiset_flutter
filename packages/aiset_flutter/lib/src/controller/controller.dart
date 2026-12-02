/// The headless editor controller of the Flutter layer
/// (`SPEC.md` amendments 15, 16 and 18, stage 3a slice).
///
/// The controller owns the editor SEMANTICS — the current snapshot,
/// the staged operation list (the draft), the dirty flag, the
/// validation of the CANDIDATE, the revision-conflict state and the
/// permission view of the principal — and performs no rendering
/// and no storage access of its own. It is constructed OVER a
/// bootstrap session (the host owns connection and
/// storage, `SPEC.md` amendment 11); every command that
/// changes the document goes through the full [AisetService]
/// pipeline (HUI-09: the service re-checks every staged command,
/// the controller never re-implements validation or
/// authorization, and no visible button replaces a service
/// check).
///
/// Presentation (3b+) reads the state getters and the
/// `canEdit`/`canAdd`/`canRemove`/`canRename`/`canMove`/`canDrop`
/// queries; it never touches storage. `AisetEditor(controller:
/// controller)` is the planned minimal embedding shape
/// (`SPEC.md` amendment 16) — that widget arrives in a later slice; the
/// controller below IS the current public surface of this package.
library;

import 'dart:async' show unawaited;

import 'package:aiset_core/aiset_core.dart';
import 'package:flutter/foundation.dart';

part 'types.dart';
part 'search.dart';

/// A headless, widget-free editor over one bootstrapped document.
///
/// ## State model
///
/// * [snapshot] — the CURRENT authorized [AisetSnapshot]: exactly
///   what [AisetService.load] projected for [principal] (secret
///   subtrees the principal may not read are absent from its
///   trees, `secret_redacted` issues name the paths,
///   `rawSourceVisible` says whether the source text of the
///   document is open). The controller keeps NO second copy of
///   the document data.
/// * [stagedOperations] — the draft: an ORDERED, unmodifiable
///   list of the Python-compatible [AisetOperation] envelopes. The
///   order IS the batch order (`SPEC.md` amendment 8: operations
///   apply sequentially to one candidate and the whole batch
///   commits by one conditional write or not at all), so the draft's
///   atomicity is the service's own batch vocabulary; the controller
///   invents no transaction concept of its own.
/// * [isDirty] — whether the draft holds at least one operation.
///   Staging, clearing and a committed apply drive it; nothing else
///   does. An apply retires ONLY the batch it submitted, so an edit
///   staged while that call was in flight stays pending and keeps
///   the editor dirty (`proposal_1.md` item #2).
/// * [lastValidation] — the most recent [validatePending] answer,
///   stamped with the draft epoch and the revision it was checked
///   against ([validationIsCurrent]).
/// * [conflict] — the revision-conflict state
///   (`SPEC.md` amendment 8): set when an [applyPending] call
///   answered `REVISION_CONFLICT`, cleared by a successful [reload]
///   or [applyPending]. While it is set the draft is preserved
///   untouched for the user's reread/diff/rebase/cancel choice.
/// * The view hints below.
///
/// ## View hints (not authoritative)
///
/// [expandAll]/[collapseAll] and the [showAbsent]/[valuesAsText]
/// flags are UI STATE the controller carries so the command list of
/// `SPEC.md` amendment 15 is fully served headlessly. They decide
/// NOTHING about data visibility: the service's authorization
/// projection is the only authority, and a widget that renders
/// `showAbsent` still renders only the paths the principal may see.
///
/// ## Change events — DECISION(ChangeNotifier)
///
/// DECISION(ChangeNotifier): the controller extends
/// [ChangeNotifier] rather than exposing a hand-rolled `Stream<void>`,
/// because this is a Flutter package and every Flutter consumer
/// already knows the protocol (`AnimatedBuilder`, `ValueNotifier`
/// idioms, `context.watch` adapters). A single broadcast
/// notification per state transition is exactly the minimal
/// "controller changed" stream the slice allows, with no event-type
/// vocabulary to pin before the widgets exist. [ChangeNotifier] is
/// render-free. Host ownership follows `SPEC.md` amendment 18:
/// the editor widget must NOT dispose a controller it was handed;
/// the host owns it and calls [dispose] (the convenience shells of
/// 3e dispose controllers they created internally).
///
/// ## Draft isolation seam (`SPEC.md` amendment 18)
///
/// Nothing subform-specific lives here yet: a subform session (3c+)
/// builds its local operation list over the controller's CURRENT base
/// view and merges the accepted patch back through
/// [stageOperations]; the draft epoch ([draftEpoch]) and the immutable
/// [stagedOperations] view are the seam this slice prepares.
class AisetEditorController extends ChangeNotifier {
  /// Builds the controller over a completed bootstrap session — the
  /// pattern the host glue of `examples/basic_editor` and every later
  /// embedding follows:
  ///
  /// ```dart
  /// final result = await AisetBootstrap(
  ///   source: AisetBootstrapSourceMemory(store),
  ///   documentId: 'cfg',
  ///   principal: Principal.demo(),
  ///   descriptorSource: descriptorText,
  /// ).run();
  /// final session = result.session!;
  /// final controller = AisetEditorController.fromBootstrap(session);
  /// ```
  ///
  /// The controller uses [session]'s service, document id and
  /// principal, and starts on [AisetBootstrapSession.snapshot] —
  /// unless [initialSnapshot] passes a copy this principal loaded
  /// later (e.g. a per-principal projection obtained from
  /// [AisetService.load]).
  ///
  /// The session's snapshot may be the startedEmpty placeholder
  /// (`SPEC.md` amendment 11): an absent source is not an invalid
  /// one, and the first write of a placeholder document is an
  /// ordinary revision-checked pipeline write.
  AisetEditorController.fromBootstrap(
    AisetBootstrapSession session, {
    AisetSnapshot? initialSnapshot,
    this._locale,
    this._translator,
    this.searchLanguageMode = AisetSearchLanguageMode.localeAndDefault,
  })  : service = session.service,
        documentId = session.documentId,
        principal = session.principal,
        _session = session,
        _snapshot = initialSnapshot ?? session.snapshot {
    _activate();
  }

  /// The bare wiring for a host that registered its document without
  /// [AisetBootstrap] (`SPEC.md` amendment 14): the service, the
  /// registered [documentId], the [principal] this editor acts as,
  /// and the [snapshot] the editor starts on. Prefer
  /// [AisetEditorController.fromBootstrap]; this exists so the
  /// mandatory `register → load → controller` contract of
  /// `SPEC.md` amendment 14 needs no bootstrap.
  AisetEditorController({
    required this.service,
    required this.documentId,
    required this.principal,
    required AisetSnapshot snapshot,
    this._locale,
    this._translator,
    this.searchLanguageMode = AisetSearchLanguageMode.localeAndDefault,
  })  : _session = null,
        // The parameter is publicly named `snapshot`; the
        // field it initializes is private.
        // ignore: prefer_initializing_formals
        _snapshot = snapshot {
    _activate();
  }

  /// The service every command goes through.
  final AisetService service;

  /// The registered document this controller edits.
  final String documentId;

  /// The actor the editor acts as. Commands pass it to the service
  /// verbatim; the service is what enforces it.
  final Principal principal;

  /// The bootstrap session this controller was built over, when it
  /// was (`SPEC.md` amendment 14: `AisetEditorController(session)`).
  AisetBootstrapSession? get session => _session;

  final AisetBootstrapSession? _session;

  AisetSnapshot? _snapshot;

  // -- live change events (stage-4 slice 4f, `SPEC.md` amendment 8) -----------

  /// The ONE subscription this controller holds for its
  /// lifetime (`SPEC_.md` amendment 8, 4f): registered in
  /// the constructor against the service, cancelled in [dispose], never
  /// re-created. `null` when the principal may not even
  /// ask for notifications (the service gates `subscribe` on
  /// [AisetPermission.readEffective]) or when the document id is
  /// not registered yet — exactly as before 4f, the manual [reload] stays
  /// the refresh path then. The widget layer never sees the handle.
  SubscriptionHandle? _subscription;

  /// How many times this controller adopted an EXTERNAL change through its
  /// 4f subscription — a commit from another window or another actor —
  /// rather than through a user command. The editor widget reports
  /// each refresh on its status line; a host may render its own affordance.
  /// The counter moves ONLY for a refresh that actually reread the state.
  int get externalRefreshCount => _externalRefreshCount;
  int _externalRefreshCount = 0;

  // -- internals of the 4f live refresh ---------------------------------------

  /// The one per-constructor activation hook: nothing else runs
  /// at construction today, and the 4f subscription is the only work.
  void _activate() => _subscribe();

  /// Registers this controller's ONE subscription (`SPEC_.md` amendment 8,
  /// slice 4f). Both constructors call it and nothing else does: the handle
  /// belongs to the CONTROLLER, not to a snapshot, so it survives every
  /// [_snapshot] assignment and is released once, in [dispose].
  ///
  /// The watch set is the root pointer `const <String>['']`:
  /// `SubscriptionHandle.matches` counts a watched pointer that CONTAINS the
  /// changed pointer as an overlap (`subscriptions.dart:82-86`), every JSON
  /// Pointer begins with `/`, so the root overlaps EVERY change of the
  /// document. An EMPTY path list is not "everything" — the registry
  /// refuses it with `BAD_REQUEST` on purpose (`subscriptions.dart:109`),
  /// "an empty filter would mean everything and invite a host to subscribe
  /// to a whole document without deciding it" — so the root pointer is
  /// the honest spelling of the decision this slice does make: the editor
  /// watches its whole document, and the SERVICE decides per
  /// delivery which of those changes the principal may hear about
  /// (SEC-01; HUI-09, the controller re-derives nothing).
  ///
  /// A registration that the service refuses is NOT fatal and is NOT
  /// re-derived here: `subscribe` gates on [AisetPermission.readEffective]
  /// (`service.dart:216`) and answers `NOT_FOUND` for a document
  /// the service does not know. Such a controller simply keeps the pre-4f
  /// contract — the manual [reload] is its refresh path — because
  /// "may not watch the document" must not become "may not construct an
  /// editor over it". [_subscription] stays `null`; no state pretends
  /// to be live.
  void _subscribe() {
    try {
      _subscription = service.subscribe(
        documentId,
        const <String>[''],
        _onExternalChange,
        principal: principal,
      );
    } on AisetFailure {
      // Refused (a principal with no effective read) or an
      // unregistered id: the controller is simply not
      // live, exactly as it was before 4f. `reload` remains the
      // refresh path and the manual Reload command is
      // never removed.
      _subscription = null;
    }
  }

  /// The 4f listener. On a delivered event the controller rereads
  /// the authoritative state through the service ([reload], which also
  /// refreshes the UI-1b capability map and clears the conflict and
  /// validation state) and notifies its listeners, so the open editor
  /// shows another window's commit WITHOUT any Reload tap.
  ///
  /// The dirty check runs SYNCHRONOUSLY here, before
  /// any work is scheduled, and it is what makes a SELF-commit
  /// invisible to this listener. The service delivers the event
  /// INSIDE the committing call (`_deliver` is awaited before
  /// `applyOperations` returns), and the controller clears its
  /// draft only AFTER that call returns, so at delivery time the
  /// controller's OWN [applyPending] is still `isDirty` and returns here
  /// without scheduling anything — no reload, no extra notification,
  /// no timer. `SPEC.md` amendment 8's rule for the genuinely
  /// external case is the same one: a draft that holds uncommitted work
  /// is never silently re-based (a stale draft must answer
  /// `REVISION_CONFLICT` on the user's next validate/apply and write nothing,
  /// exactly as the REV-01 scenario pins), so the conflict
  /// machinery — not a live reload — is the honest path for a
  /// dirty editor.
  ///
  /// A refresh that IS needed is deferred to the next
  /// microtask rather than run inline. A panel command
  /// (Doctor apply, Import commit) writes through the service
  /// directly and stays `!isDirty`, so it does reach here; if
  /// the reload ran inline it would notify the widget in the middle of the
  /// panel's own `await` and trip its stale-generation guard. The microtask runs
  /// the refresh after the current delivery chain has yielded,
  /// before the next frame — so the amendment-8 "no Reload tap"
  /// contract holds for the external case this slice targets. By then
  /// a self-commit has already adopted [ChangeEvent.revision] into its
  /// own snapshot, and [_adoptExternalChange] skips it.
  ///
  /// The deferral is a [Future.microtask], deliberately NOT a
  /// `Timer`: a zero-duration `Timer` registers with the host's async
  /// machinery and, being fire-and-forget with no field to
  /// cancel it, survives the controller's disposal — which
  /// trips the widget-test invariant "no Timer pending after
  /// the tree is disposed" for any host with TWO controllers
  /// over one service (the multi-window case this slice exists for).
  /// A microtask cannot leak that way, and the [_disposed]
  /// guards in the scheduled body make a post-teardown
  /// continuation a no-op.
  ///
  /// It never lets anything escape: [reload] reports a refusal as an
  /// [AisetReloadResult] and does not throw by contract, and the refresh
  /// runs off the delivery stack, so the committed write of the OTHER
  /// window stands regardless (amendment 9).
  void _onExternalChange(ChangeEvent event) {
    if (_disposed) return;
    if (isDirty) return;
    Future<void>.microtask(() => _adoptExternalChange(event));
  }

  /// The deferred half of [_onExternalChange].
  ///
  /// The revision guard is the last self-echo filter: a panel
  /// command of THIS controller committed [event.revision] and its own
  /// `reload()` has already adopted it by the time the timer fires, so
  /// the state is current and nothing is re-read. A
  /// failed reread leaves the revision unmoved and so is never
  /// counted as a refresh.
  void _adoptExternalChange(ChangeEvent event) {
    if (_disposed) return;
    if (isDirty) return;
    if (_snapshot?.sourceRevision == event.revision) return;
    // `reload()` notifies and refreshes the capability map itself; a
    // service refusal is a reported result, never a throw. A
    // refresh that fails OUTSIDE the reload contract (a
    // dispose race on `_ensureOpen`, or a non-`AisetFailure` from the
    // read — finding RV-03) is swallowed here: the live
    // refresh is best-effort, the committed write of the other window
    // still stands (amendment 9), and the next manual Reload recovers.
    unawaited(reload().then((_) {
      if (_disposed) return;
      if (_snapshot?.sourceRevision == event.revision) _externalRefreshCount++;
      _notify();
    }).catchError((Object _) {
      // No state to touch: the failure left the last
      // snapshot in place, which is exactly what a best-effort
      // refresh must degrade to. Nothing escapes into the delivery stack.
    }));
  }

  // The cached getTree capability map (UI-1b, `proposal_stage4_service_operations.md`
  // §D6 ESCALATE-1 / §A3 step (b)): the SINGLE capability source the `can*`
  // queries below answer from, so the controller keeps no second
  // copy of the write path's rules (the F-V2B drift class). `_treeCacheGeneration`
  // bumps whenever [_snapshot] mutates, so a refresh started against an
  // older snapshot can never overwrite the newer map; a NULL cache is
  // the legitimate degraded state (a principal with neither tree read, or a
  // controller that has not loaded yet) and the `can*` methods then
  // answer from the COMPILED DESCRIPTOR — the pre-UI-1b logic, kept as the
  // documented fallback. Entirely private state: the public API is the
  // same `bool can*(String path)` contract of amendment 16.
  AisetTreeNode? _treeCache;
  int _treeCacheGeneration = 0;

  final List<AisetOperation> _staged = [];

  // The batches the [applyPending] calls that are IN FLIGHT right now
  // submitted, each the unmodifiable COPY the call handed to
  // the service. An entry exists exactly while that write is
  // unsettled: the call adds its copy before the await and
  // removes it in its `finally`. Because `stageOperations` only
  // APPENDS to the tail and the draft commands below refuse to
  // touch a submitted slot, a batch stays the leading
  // `batch.length` slots of [_staged] for the whole flight.
  // These are the operations the draft commands must NOT
  // discard while their outcome is unknown
  // (`proposal_1.md` item #2's "same boundary for Revert/remove during
  // Apply").
  final List<List<AisetOperation>> _inFlightBatches = [];

  AisetConflictState? _conflict;
  // Counts how many times a conflict has been ARMED. An
  // `applyPending` call records it on entry and only
  // clears `_conflict` on success if the count is unchanged, so a
  // concurrent call's freshly armed conflict is never erased (TB-F2).
  int _conflictArmedGen = 0;
  AisetPendingValidation? _lastValidation;
  int _draftEpoch = 0;
  bool _allExpanded = false;
  bool _allCollapsed = false;
  bool _showAbsent = false;
  bool _valuesAsText = false;
  bool _disposed = false;
  String? _locale;
  DescriptorTranslator? _translator;

  // -- state getters ----------------------------------------------------------

  /// The current authorized snapshot, or `null` before the first
  /// load. A [AisetEditorController.fromBootstrap] controller has one
  /// from the start because the bootstrap already loaded the
  /// document. The snapshot object itself is immutable by
  /// the service contract (`SPEC.md` amendment 2).
  AisetSnapshot? get snapshot => _snapshot;

  /// The document's compiled descriptor (the registration's own object).
  CompiledDescriptor get descriptor => service.descriptorOf(documentId);

  /// The draft: the staged operations in batch order, as an
  /// unmodifiable view (`SPEC.md` amendment 2's immutability rule
  /// applied to the list the UI reads).
  List<AisetOperation> get stagedOperations => List<AisetOperation>.unmodifiable(_staged);

  /// The `SPEC.md` amendment 15 spelling of [stagedOperations]
  /// ("getPendingOperations"): the same draft, the same order.
  List<AisetOperation> get pendingOperations => stagedOperations;

  /// Whether the draft holds at least one staged operation.
  bool get isDirty => _staged.isNotEmpty;

  /// The draft version counter, bumped whenever the draft changes or
  /// commits, so a subform or an async validator can
  /// detect that the answer it prepared belongs to a stale
  /// draft (`SPEC.md` amendment 18's stale-result protection — the
  /// 3c+ subform seam).
  int get draftEpoch => _draftEpoch;

  /// The pending revision conflict, or `null`. While non-`null` the
  /// UI offers reread / diff / rebase / cancel over the PRESERVED
  /// draft (`SPEC.md` amendment 8).
  AisetConflictState? get conflict => _conflict;

  /// The most recent [validatePending] answer, or `null`.
  /// Cleared when the draft or the document revision changes, so a
  /// stale green check never outlives the candidate it described.
  AisetPendingValidation? get lastValidation => _lastValidation;

  /// Whether [validation] still describes the current draft at the
  /// current revision (both stamps must match). A widget that kept an
  /// older answer checks it here instead of trusting it.
  bool validationIsCurrent(AisetPendingValidation validation) =>
      validation.draftEpoch == _draftEpoch &&
      validation.checkedAgainstRevision == _snapshot?.sourceRevision;

  // -- locale and text rendering ---------------------------------------

  /// The locale descriptor titles and descriptions resolve
  /// for (`SPEC_.md` amendments 41/43; `null` means the locale-unaware
  /// reader, which gets the descriptor default language). The widget
  /// layer (3b+) keeps this in step with the app locale; the
  /// controller holds the value so [search] and the hit
  /// rendering honor amendment 42's MUST tier headlessly.
  ///
  /// Changing it notifies listeners — it changes what [search]
  /// renders — and leaves the remembered validation alone: a
  /// locale change cannot invalidate a candidate check.
  String? get locale => _locale;

  set locale(String? value) {
    if (_locale == value) return;
    _locale = value;
    _notify();
  }

  /// The host translator for descriptor text
  /// (`SPEC_.md` amendments 41 and 46), applied to the displayed and
  /// searched title/description.
  DescriptorTranslator? get translator => _translator;

  set translator(DescriptorTranslator? value) {
    if (_translator == value) return;
    _translator = value;
    _notify();
  }

  /// Whether search also matches every language entry of a localized
  /// text (the MAY tier of `SPEC_.md` amendment 42).
  AisetSearchLanguageMode searchLanguageMode;

  // -- view hints (documented as hints, not authoritative) ---------------------

  /// Whether the last view command was [expandAll].
  bool get allExpanded => _allExpanded;

  /// Whether the last view command was [collapseAll].
  bool get allCollapsed => _allCollapsed;

  /// View hint: show absent keys of the authorized view
  /// (`SPEC.md` amendment 15 "absent-keys view"). It grants no read:
  /// a path the projection dropped is not in the trees, and this flag
  /// never puts it back.
  bool get showAbsent => _showAbsent;

  set showAbsent(bool value) {
    if (_showAbsent == value) return;
    _showAbsent = value;
    _notify();
  }

  /// View hint: render values as text (`SPEC.md` amendment 15
  /// "values-as-text view"). The masking rules of `SPEC_.md`
  /// amendment 44 apply to whatever this view renders; the controller
  /// itself carries no unprojected values, so there is nothing here to
  /// mask.
  bool get valuesAsText => _valuesAsText;

  set valuesAsText(bool value) {
    if (_valuesAsText == value) return;
    _valuesAsText = value;
    _notify();
  }

  /// View command: mark the whole tree expanded. Rendering consumes
  /// the flag in 3b+; the controller stores UI state only.
  void expandAll() {
    _allExpanded = true;
    _allCollapsed = false;
    _notify();
  }

  /// View command: mark the whole tree collapsed.
  void collapseAll() {
    _allCollapsed = true;
    _allExpanded = false;
    _notify();
  }

  // -- draft commands ----------------------------------------------------------

  /// Appends [operation] to the draft. Staging is a local act: nothing
  /// reaches storage and no service check runs at staging time —
  /// [validatePending] and [applyPending] re-check EVERY operation
  /// through the service pipeline (HUI-09), against the current revision.
  ///
  /// Awaited for the uniform async command surface (the
  /// [ChangeNotifier] notification lands before the future
  /// completes); a later slice may add staging-time hints without
  /// breaking this signature.
  Future<void> stageOperation(AisetOperation operation) => stageOperations([operation]);

  /// Appends every operation of [operations] to the draft, in order:
  /// one multi-operation call is exactly the atomic batch that a later
  /// [applyPending] commits (`SPEC.md` amendment 8).
  Future<void> stageOperations(Iterable<AisetOperation> operations) async {
    _ensureOpen();
    final added = operations.toList(growable: false);
    if (added.isEmpty) return;
    _staged.addAll(added);
    _draftEpoch++;
    _lastValidation = null;
    _notify();
  }

  /// Drops the staged operation at [index]. Structural drafts
  /// (add-then-edit-the-added-key) address positions; a later slice
  /// may add a stable per-row identity on the binding layer (3b/3c)
  /// without changing this command.
  ///
  /// Throws the stable `BAD_REQUEST` failure for an out-of-range
  /// index — a caller error, stated explicitly — and the same failure
  /// for the position of an operation an [applyPending] call has
  /// ALREADY SUBMITTED and is still awaiting (the batch protection
  /// [_submittedPrefixLength] documents; the same boundary
  /// [clearStaged] applies to Revert): dropping it here would lose an
  /// edit whose outcome is not established yet, possibly already
  /// committed.
  void removeStaged(int index) {
    _ensureOpen();
    if (index < 0 || index >= _staged.length) {
      throw AisetFailure(
          AisetErrorCode.badRequest, 'No staged operation at index $index');
    }
    if (index < _submittedPrefixLength) {
      throw AisetFailure(
        AisetErrorCode.badRequest,
        'Staged operation $index is part of an Apply in flight; it cannot be '
            'removed until that write settles',
      );
    }
    _staged.removeAt(index);
    _draftEpoch++;
    _lastValidation = null;
    _notify();
  }

  /// Empties the draft. The dirty flag drops with it; the snapshot,
  /// the conflict state and the view hints are untouched.
  ///
  /// THE RULE FOR A CONCURRENT APPLY (`proposal_1.md` item #2,
  /// pinned by `test/controller_apply_retire_test.dart`): Revert drops
  /// ONLY the operations no in-flight Apply has submitted. The
  /// submitted prefix stays — its write is not established, so
  /// discarding it here could throw away an edit the store
  /// already holds, and its own Apply settles it (a
  /// stored batch retires, a refusal keeps it for
  /// retry). Nothing this command drops was ever handed to
  /// the service, which is exactly what "revert my UNSAVED
  /// draft" asks for. A draft consisting only of submitted
  /// operations is left untouched, and an
  /// unchanged draft notifies nobody.
  void clearStaged() {
    _ensureOpen();
    final protectedCount = _submittedPrefixLength;
    if (_staged.length == protectedCount) return; // empty, or only in-flight slots
    _staged.removeRange(protectedCount, _staged.length);
    _draftEpoch++;
    _lastValidation = null;
    _notify();
  }

  /// Revert: drop the unsaved draft — the amendment 15 "Revert"
  /// command. Same effect as [clearStaged]; named for the button
  /// vocabulary (Apply / Validate / Revert / Reload of
  /// `SPEC.md` amendment 15).
  void revert() {
    _ensureOpen();
    clearStaged();
  }

  // -- service-backed commands --------------------------------------------------

  /// Validate: dry-runs the WHOLE draft through the service pipeline
  /// (`SPEC.md` amendments 8 and 15 — the pipeline stops after
  /// validation and preservation, answers with the candidate text and
  /// its issues, runs no probe and writes nothing). Returns the answer for
  /// the submitted draft; only a still-current answer becomes [lastValidation].
  ///
  /// An empty draft has nothing to check: it answers valid with
  /// no service call, and its candidate is the source text itself
  /// (omitted when the source is not visible to this principal).
  /// [AisetPendingValidation] for a batch the pipeline would refuse
  /// with `VALIDATION_ERROR` is reported by its ISSUES — the
  /// answer to "what would happen?" — while a refusal that never
  /// reached a candidate (a stale revision, a denied permission, a
  /// preservation conflict) keeps its [AisetPendingValidation.failure].
  Future<AisetPendingValidation> validatePending() async {
    _ensureOpen();
    final snapshot = _snapshot ?? await load();
    final checkedEpoch = _draftEpoch;
    if (_staged.isEmpty) {
      return _rememberValidation(AisetPendingValidation._(
        valid: true,
        issues: const [],
        candidateText: snapshot.rawSourceVisible ? snapshot.sourceText : null,
        checkedAgainstRevision: snapshot.sourceRevision,
        draftEpoch: checkedEpoch,
      ));
    }
    final operations = List<AisetOperation>.unmodifiable(_staged);
    final AisetWriteResult write;
    try {
      write = await service.applyOperations(
        documentId,
        operations,
        expected: snapshot.revisionPair,
        principal: principal,
        dryRun: true,
      );
    } on AisetFailure catch (failure) {
      // A caller error (an unregistered document id) means the
      // check itself could not run; answer with it, like every
      // command here answers with values.
      return _rememberValidation(AisetPendingValidation._(
        valid: false,
        issues: failure.issues,
        checkedAgainstRevision: snapshot.sourceRevision,
        draftEpoch: checkedEpoch,
        failure: failure,
      ));
    }
    final failure = write.failure;
    // A dry run REPORTS an invalid batch instead of refusing it
    // (service contract): the only failure shape that means
    // "the batch is wrong, and here is how".
    final reportedAsIssues =
        failure != null && failure.code == AisetErrorCode.validationError;
    return _rememberValidation(AisetPendingValidation._(
      valid: reportedAsIssues
          ? !write.issues.any((issue) => issue.severity == AisetSeverity.error)
          : write.valid,
      issues: write.issues,
      candidateText: write.candidateText,
      failure: reportedAsIssues ? null : failure,
      checkedAgainstRevision: snapshot.sourceRevision,
      draftEpoch: checkedEpoch,
    ));
  }

  /// Apply: commit the whole draft as ONE batch through the full
  /// pipeline — authorize → revisions → candidate → resolve →
  /// validate → preserve → probe → recheck → commit → apply →
  /// audit (`SPEC.md` amendments 8 and 16; HUI-09: the service
  /// re-checks everything the widgets allowed).
  ///
  /// What is submitted is a SNAPSHOT of the draft taken up front; an
  /// operation staged WHILE this call is in flight joins the draft
  /// later and is NOT part of this batch. On success ONLY THE
  /// SUBMITTED BATCH retires from the draft (`proposal_1.md` item #2):
  /// an edit staged during the await stays visible and keeps the
  /// editor dirty for its own Apply — never a blind `_staged.clear()`
  /// and never a prefix count of a list other code may
  /// have appended to or removed from. On a full success the
  /// snapshot advances to the freshly loaded authorized copy (the
  /// revision moved) and [conflict] clears. On
  /// any refusal the draft is PRESERVED —
  /// including the `REVISION_CONFLICT` case, which sets [conflict]
  /// for the user's reread/diff/rebase/cancel choice. There is no
  /// automatic retry and no blind re-write: an uncertain
  /// outcome is RE-READ (`SPEC.md` amendment 8). Because the base moved
  /// under it, a surviving later edit is NOT silently rewritten onto
  /// the committed result (`SPEC.md` amendment 8, the same rule [reload]
  /// states for a kept draft): it stays pending as the user
  /// staged it, and the next [validatePending]/[applyPending]
  /// re-checks it through the service against the fresh revision, where
  /// a batch that no longer applies is refused and preserved for explicit
  /// review. An empty draft is
  /// refused exactly as the service refuses an empty batch
  /// (`BAD_REQUEST`), with nothing written.
  Future<AisetApplyOutcome> applyPending() async {
    _ensureOpen();
    // TB-F2: the conflict generation armed by the CALL that
    // entered here; see the scoped clear in the success path.
    final armedOnEntry = _conflictArmedGen;
    final snapshot = _snapshot ?? await load();
    final operations = List<AisetOperation>.unmodifiable(_staged);
    // The batch this call submitted. It is protected from the
    // draft commands for the WHOLE unsettled period —
    // the service call, the post-commit reload and the retirement
    // below — which is why the `finally` wraps the whole body
    // rather than only the await. Protection is positional
    // (see [_submittedPrefixLength]); RETIREMENT is by
    // occurrence identity (see
    // [_retireSubmittedBatch]), so an edit staged during the
    // await never goes with this batch.
    _inFlightBatches.add(operations);
    try {
      final AisetWriteResult write;
      try {
        write = await service.applyOperations(
          documentId,
          operations,
          expected: snapshot.revisionPair,
          principal: principal,
        );
      } on AisetFailure catch (failure) {
        // A caller error before the pipeline ran (an unregistered id).
        // Nothing was written; the draft stands.
        return AisetApplyOutcome._(status: AisetApplyStatus.refused, failure: failure);
      }
      final failure = write.failure;
      final code = failure?.code;

      if (write.commit?.uncertain == true ||
          (code == AisetErrorCode.storageError &&
              (failure!.message.contains('could not be established')))) {
        // The service already re-read the state internally
        // (amendment 8); the editor aligns its snapshot with the
        // established reality and KEEPS the draft. The write
        // is never repeated blindly. NOTHING retires
        // here, the submitted batch included: its outcome is exactly
        // what could not be established, so dropping it
        // could lose an edit the store already holds.
        await _adoptCurrent();
        return AisetApplyOutcome._(
            status: AisetApplyStatus.uncertain, write: write, failure: failure);
      }
      if (code == AisetErrorCode.revisionConflict) {
        _conflictArmedGen++;
        _conflict = AisetConflictState._(
          failure: failure!,
          editorRevision: snapshot.sourceRevision,
          storedRevision: _revisionTokenFromDetail(failure.detail),
        );
        _lastValidation = null;
        _notify();
        return AisetApplyOutcome._(
            status: AisetApplyStatus.conflict, write: write, failure: failure);
      }
      if (write.stored) {
        try {
          _snapshot = await service.load(documentId, principal: principal);
          // The snapshot moved: the capability map is refreshed
          // with it (UI-1b). On the failed load above the
          // kept snapshot stays the editor's view, so the kept cache
          // stays its map; nothing stale is adopted either way.
          await _refreshTreeCache();
        } on AisetFailure {
          // A principal with `write` but no effective read cannot
          // refresh the view: the commit still stands, so the
          // previous snapshot is kept and only the submitted batch is
          // retired. The next command re-checks against
          // the service either way.
        }
        _retireSubmittedBatch(operations);
        _draftEpoch++;
        // TB-F2: another concurrent `applyPending` may have armed
        // its OWN conflict since we entered; clearing it here would
        // erase that unrelated state. The clear is therefore scoped
        // to the generation this call saw on entry. The
        // single-apply contract test
        // `controller_conflict_permissions_test.dart` still passes:
        // a lone Apply never mismatches the counter at the clear
        // point.
        if (_conflictArmedGen == armedOnEntry) _conflict = null;
        _lastValidation = null;
        _notify();
        // `apply_failed` is STILL `stored: true`
        // (amendment 8/APP-01): the batch is on disk and retires
        // exactly once, here. The status tells the host that
        // applying the committed change failed; a later retry
        // re-stages from the draft, it never re-submits this
        // batch from a draft that still holds it.
        return AisetApplyOutcome._(
          status: write.applicationState == ApplicationState.applyFailed
              ? AisetApplyStatus.applyFailed
              : AisetApplyStatus.applied,
          write: write,
        );
      }
      // Any other refusal: FORBIDDEN, SECRET_ACCESS_DENIED,
      // VALIDATION_ERROR, BAD_REQUEST (an empty batch),
      // COMMENT_PRESERVATION_CONFLICT, REVISION_REQUIRED, or a
      // rejected storage outcome. Nothing was written (every refusal
      // precedes the commit, service contract); the draft and the
      // conflict state stay as they were, and the validation stamp is
      // cleared because the candidate it described is no
      // longer known-current.
      _lastValidation = null;
      _notify();
      return AisetApplyOutcome._(
          status: AisetApplyStatus.refused, write: write, failure: failure);
    } finally {
      _inFlightBatches.remove(operations);
    }
  }

  /// Reload: reread the authoritative source through the service and
  /// adopt a valid external edit (`SPEC.md` amendments 8 and 11 —
  /// the amendment 15 "Reload" command). The draft is KEPT:
  /// `SPEC.md` amendment 8 forbids silently dropping the user's work
  /// — and equally forbids silently applying it to the new base; the
  /// next [validatePending]/[applyPending] re-checks the kept draft
  /// against the fresh revision.
  ///
  /// A successful reload CLEARS the [conflict] state: the editor now
  /// sits on the revision the source holds. A failed reload keeps the
  /// state untouched and answers with the service's own stable failure
  /// — a refusal or a storage break is never an absent document
  /// (`SPEC.md` amendments 11 and 26; a reread of an absent
  /// document is `NOT_FOUND`, exactly what
  /// `SPEC.md` amendment 11's distinction demands).
  Future<AisetReloadResult> reload() async {
    _ensureOpen();
    final AisetSnapshot next;
    try {
      next = await service.reread(documentId, principal: principal);
    } on AisetFailure catch (failure) {
      return AisetReloadResult._(failure: failure);
    }
    _snapshot = next;
    // The authoritative base moved: the capability map is
    // refreshed with it (UI-1b).
    await _refreshTreeCache();
    _conflict = null;
    _lastValidation = null;
    _notify();
    return AisetReloadResult._(snapshot: next);
  }

  /// Loads (or re-serves the service's cached) authorized snapshot
  /// and makes it current. The bootstrap already loaded the document,
  /// so this is the explicit entry of the `load → controller` contract
  /// of `SPEC.md` amendment 14 and the refresh path a widget calls on
  /// first build. It propagates the service's own failure for an
  /// unreadable or forbidden state.
  Future<AisetSnapshot> load() async {
    _ensureOpen();
    final loaded = await service.load(documentId, principal: principal);
    _snapshot = loaded;
    // Alongside the snapshot the controller caches the getTree
    // capability map the can* queries answer from (UI-1b).
    await _refreshTreeCache();
    _notify();
    return loaded;
  }

  // -- the raw source view (`SPEC.md` amendment 14, slice 4d) ---------------------

  /// The stored source text behind the CURRENT snapshot: the "raw
  /// source" view of `SPEC.md` amendment 14 (T-64, SRC-01), served
  /// read-only — there is no write path through here, and the view
  /// shows exactly what was loaded.
  ///
  /// What is returned is [AisetSnapshot.sourceText]: the lossless
  /// CST source text of the stored document with its comments,
  /// placeholders and formatting — NOT the JSON5 candidate re-encode
  /// the validate surface reports.
  ///
  /// The answer is the service's SEC-01 projection and nothing else:
  /// a principal without [AisetPermission.readSource] — and a
  /// document whose raw source the projection withholds from this
  /// principal (`AisetSnapshot.rawSourceVisible` false, the same
  /// state whose [AisetSnapshot.sourceText] READ throws
  /// `SECRET_ACCESS_DENIED`; see `SPEC.md` amendment 26/SEC-01) —
  /// gets `null`. This method introduces NO second redaction
  /// mechanism and grants nothing the principal's own permissions do
  /// not already give.
  ///
  /// A caller failure (a document that vanished since the last load)
  /// propagates as the service's typed [AisetFailure] — never a
  /// silent downgrade to `null`.
  ///
  /// [includeSecrets] asks for the view WITH the secret values. It
  /// does NOT make the read permission-free and it strips
  /// nothing either: the service applies the principal's own SEC-01
  /// projection to the read no matter what the flag says, so both
  /// spellings answer from the same authorized snapshot.
  Future<String?> loadSource({bool includeSecrets = false}) async {
    _ensureOpen();
    // The `readSource` gate is the whole-document-surface
    // precedent of `AisetService.exportDocument`; the
    // [includeSecrets] flag is deliberately inert against the
    // permission model — it never adds a read and never invents a
    // redaction, so the authorized snapshot IS the answer either way.
    if (!principal.has(AisetPermission.readSource)) return null;
    final snapshot = _snapshot ?? await service.load(documentId, principal: principal);
    if (!snapshot.rawSourceVisible) return null;
    return snapshot.sourceText;
  }

  /// The raw descriptor view of `SPEC.md` amendment 14 (the
  /// `settings_descriptor_raw` binding of T-64): the exact descriptor
  /// SOURCE text the document is registered with — not a
  /// re-encode of the compiled descriptor.
  ///
  /// The service is the enforcement point
  /// ([AisetService.descriptorSourceOf] throws `FORBIDDEN` without the
  /// permission); the [AisetPermission.descriptorRaw] check here is
  /// what lets the headless contract answer `null` for "no view"
  /// instead of throwing, like [loadSource].
  ///
  /// A descriptor is metadata (titles, defaults, pointers — never a
  /// configured value), so the SEC-01 projection does not apply to
  /// it; `null` is answered by the permission alone. A caller
  /// failure (an unregistered document) propagates as the service's
  /// typed [AisetFailure].
  Future<String?> loadDescriptorSource() async {
    _ensureOpen();
    if (!principal.has(AisetPermission.descriptorRaw)) return null;
    return service.descriptorSourceOf(documentId, principal: principal);
  }

  // -- queries -------------------------------------------------------------------

  /// Search over the CURRENT authorized snapshot plus the descriptor's
  /// localized title and description (`SPEC.md` amendment 15,
  /// `SPEC_.md` amendment 42): a case-insensitive substring match on
  /// key, path, title, description and stored value text.
  ///
  /// SEC-01 at the controller level (`SPEC_.md` amendment 44's
  /// read-gate): rows are built ONLY from the authorized projection
  /// the service already gave this principal and from descriptor text,
  /// which holds no configured values. A secret subtree the principal
  /// may not read is structurally absent from the trees, so its
  /// VALUES — and, for such a hidden subtree, its rows — never
  /// appear; where the principal may read the path but the node is
  /// flagged `secret`, the row carries [AisetSearchHit.secret]
  /// so the widget renders amendment 44's mask instead of the value.
  /// The pointer is not the value (the accepted
  /// T2C-SECR-02 distinction), and the service's own
  /// `secret_redacted` issues on [snapshot] already name redacted
  /// pointers to every reader.
  ///
  /// Synchronous by design: the controller's loaded snapshot IS the
  /// data; no storage call happens. A locale-unaware controller
  /// ([locale] null) resolves descriptor text to the descriptor default
  /// language (`SPEC_.md` amendment 41).
  AisetSearchResults search(String query) {
    final snapshot = _snapshot;
    if (snapshot == null) {
      return AisetSearchResults._(query: query, locale: _locale, hits: const []);
    }
    final hits = _searchAuthorizedTree(
      tree: snapshot.storedTree,
      descriptor: descriptor,
      principal: principal,
      query: query,
      locale: _locale,
      translator: _translator,
      languageMode: searchLanguageMode,
    );
    return AisetSearchResults._(query: query, locale: _locale, hits: hits);
  }

  /// Reveal: resolve [path] to a reveal target descriptor against the
  /// CURRENT snapshot and descriptor (`SPEC.md` amendment 15 "errors
  /// with path and reveal/focus", the 3d diagnostics seam).
  ///
  /// This is NOT a storage poke: nothing is read, and a path that
  /// moved since the last load answers [AisetRevealTarget.found] false
  /// with its [AisetRevealTarget.reason] rather than re-fetching. A
  /// path inside a secret subtree the principal may not read answers
  /// [AisetRevealTarget.redacted] with
  /// [AisetRevealReason.redactedSecret] — the minimal honest
  /// "value hidden + reason" gate of the stage-3 secret constraint
  /// (`SPEC_.md` amendment 44).
  AisetRevealTarget revealPath(String path) {
    final snapshot = _snapshot;
    if (snapshot == null) {
      return AisetRevealTarget._(
        path: path,
        found: false,
        declared: false,
        redacted: false,
        snapshotRevision: '',
        reason: AisetRevealReason.noSnapshot,
      );
    }
    final withheld = _withheldRoot(snapshot);
    final hiddenSecret = !withheld && _secretHiddenFrom(descriptor, path, principal);
    final exists = !withheld && _pathInAuthorizedView(snapshot, path);
    final declared = _nodeAtSafe(path) != null;
    final found = exists && !hiddenSecret;

    ValueNode? identity;
    int? line;
    int? column;
    if (found && snapshot.rawSourceVisible) {
      try {
        final document = snapshot.document;
        identity = document.find(path);
        final at = locatePointer(document, path);
        line = at?.line;
        column = at?.column;
      } on Object {
        // A malformed or unreachable pointer has no
        // source position; the structural answer above stands.
        identity = null;
      }
    }
    return AisetRevealTarget._(
      path: path,
      found: found,
      declared: descriptor.nodeAt(path) != null,
      redacted: hiddenSecret,
      snapshotRevision: snapshot.sourceRevision,
      identity: identity,
      line: found ? line : null,
      column: found ? column : null,
      reason: found
          ? null
          : (withheld
              ? AisetRevealReason.withheld
              : (hiddenSecret
                  ? AisetRevealReason.redactedSecret
                  : (declared ? AisetRevealReason.absent : AisetRevealReason.undeclared))),
    );
  }

  // -- permission queries (`SPEC.md` amendments 11 and 16) ------------------------

  /// Whether the principal may write an existing value at [path]: the
  /// `settings_write` permission plus the descriptor restrictions
  /// of amendment 11's model — `read_only`, `const` and the
  /// `secret` subtree rule (a `secret` node without
  /// `settings_edit_secret` is NOT editable; the compiler inherits
  /// `secret`/`read_only` from the nearest declaring ancestor, the
  /// same flag set the write pipeline reads).
  ///
  /// This is the RENDERING conjunction of amendment 16 (3b+ disables
  /// the control it refuses); the service's answer at
  /// [applyPending] time stays authoritative (HUI-09), including the
  /// rules a per-path query cannot see (a whole-container
  /// `set` sneaking a changed protected descendant).
  ///
  /// UI-1b (`proposal_stage4_service_operations.md` §D6 ESCALATE-1): with a
  /// capability map cached from [AisetService.getTree] the answer is
  /// that node's `edit`; a path the map does not carry (or no cache at
  /// all) falls through to the descriptor conjunction below, the documented
  /// degradation of an absent snapshot cache.
  bool canEdit(String path) {
    if (path.isEmpty) return false; // the root pointer is read-only in v1, service rule
    final caps = _capsAt(_treeCache, path);
    if (caps != null) return caps.edit;
    final node = _nodeAtSafe(path);
    if (node == null) return false; // undeclared: no ordinary write vocabulary, see canDrop
    if (!principal.has(AisetPermission.write)) return false;
    if (node.readOnly || node.hasConst) return false;
    if (node.secret && !principal.has(AisetPermission.editSecret)) return false;
    return true;
  }

  /// Whether a new array item or object key may be created under the
  /// container at [containerPath] (an `add` of an append targets
  /// `/list/-`; this query takes the CONTAINER and answers for that
  /// form, which is what the widget's "add" affordance asks). The
  /// per-key governance of a dynamic object
  /// (`key_pattern`, `key_enum`) is checked by the service on apply
  /// (HUI-09), not guessed here.
  ///
  /// UI-1b: the map answers `add` for an array container and
  /// `addChild` for an object container (both probed through the write
  /// path's own `_authorizeAdd` seam, F-V2B-1), so the map-path answer
  /// is their disjunction; an array that is absent from the
  /// source answers false there where the descriptor copy answered true.
  bool canAdd(String containerPath) {
    final row = _nodeInCache(_treeCache, containerPath);
    if (row != null && row.exists) {
      return row.capabilities.add || row.capabilities.addChild;
    }
    // Not in the map, or ABSENT from the document: the
    // descriptor fallback answers — for an absent container that
    // is the create-then-fill mount point of the widget
    // (the add GOES to the row's own pointer), which is
    // exactly what the descriptor's container shape allows.
    if (!principal.has(AisetPermission.write)) return false;
    final parent = _nodeAtSafe(containerPath);
    if (parent == null) return false;
    if (parent.readOnly) return false;
    if (parent.secret && !principal.has(AisetPermission.editSecret)) return false;
    if (parent.type == 'array') {
      return parent.itemNode != null || (parent.optionNodes?.isNotEmpty ?? false);
    }
    if (parent.type == 'object') {
      return parent.children != null || parent.additionalChildren != null;
    }
    return false;
  }

  /// Whether the value at [path] may be removed: not `required`, not
  /// `read_only`, not `const`, not a fixed declared child of an object
  /// with no dynamic children (the service refuses all four), the
  /// secret edit rule honored, and the position present in the
  /// CURRENT authorized view.
  ///
  /// UI-1b: the map's `remove` IS this conjunction — the write path's own
  /// `_authorizeRemoval` seam probed at the exact pointer, plus
  /// the presence the `remove` operation requires. (The container-level
  /// `removeChild` is NOT a candidate here: it answers "could one key of
  /// this container be removed", so OR-ing it would promise removal for a
  /// closed container's own fixed position, which `applyOperations` refuses.)
  bool canRemove(String path) {
    if (path.isEmpty) return false;
    final caps = _capsAt(_treeCache, path);
    if (caps != null) return caps.remove;
    return _protectionsAllowRemoval(path) && _pathInAuthorizedView(_snapshot, path);
  }

  /// Whether the object key at [path] may be renamed: the same
  /// protection walk the service's `rename` performs (required /
  /// read-only / const / fixed declared child / secret edit rule), an
  /// OBJECT parent, plus presence in the authorized view. The new
  /// key's own governance is checked by the service on apply (HUI-09).
  ///
  /// UI-1b: the map carries no rename flag, so the map answer is the
  /// rename MECHANISM — removing the OLD key and creating the NEW one
  /// (`_applyRename` runs exactly those two gates). The removal half is the
  /// node's own `remove`; the creation half is the PARENT container's
  /// `add_child` (that capability describes the container and is false
  /// on every entry node, so the conjunction is asked where the map
  /// puts it). Scratch-adjudicated against `applyOperations`: `/profiles/p1`
  /// accepted (remove + parent addChild), `/volume`, `/locked`,
  /// `/api/token` refused (remove false), array items refused
  /// (an array's addChild is false).
  bool canRename(String path) {
    if (path.isEmpty) return false;
    final caps = _capsAt(_treeCache, path);
    if (caps != null) {
      final split = _splitSafe(path);
      if (split == null) return false; // malformed: fail closed, as below
      return caps.remove && (_capsAt(_treeCache, split.parentPointer)?.addChild ?? false);
    }
    final split = _splitSafe(path);
    if (split == null) return false;
    final parent = _nodeAtSafe(split.parentPointer);
    if (parent == null || parent.type != 'object') return false;
    return _protectionsAllowRemoval(path) && _pathInAuthorizedView(_snapshot, path);
  }

  /// Whether the array item at [path] may be moved (reordered): only
  /// items of an array move, a `read_only` or `const` ARRAY may not be
  /// reordered, and a secret item needs the secret edit permission —
  /// the service's own `move` rules, plus presence in the authorized view.
  ///
  /// UI-1b: the map's `reorder` IS these rules (the
  /// `_authorizeMove` conjunction; only an array item's entry
  /// carries it true).
  bool canMove(String path) {
    if (path.isEmpty) return false;
    final caps = _capsAt(_treeCache, path);
    if (caps != null) return caps.reorder;
    if (!principal.has(AisetPermission.write)) return false;
    final snapshot = _snapshot;
    if (snapshot == null) return false;
    final split = _splitSafe(path);
    if (split == null) return false;
    final parent = _nodeAtSafe(split.parentPointer);
    if (parent == null || parent.type != 'array') return false;
    if (parent.readOnly || parent.hasConst) return false;
    final item = _nodeAtSafe(path);
    if (item == null) return false;
    if (item.secret && !principal.has(AisetPermission.editSecret)) return false;
    return _pathInAuthorizedView(snapshot, path);
  }

  /// Whether the UNDECLARED key at [path] may be dropped (the
  /// service's `drop` operation — it never replaces the [canRemove]
  /// vocabulary for a declared key).
  ///
  /// UI-1b keeps this query DESCRIPTOR-BASED, the recorded option of
  /// the §D6 ESCALATE-1 probe note ("canDrop CANNOT be a pure
  /// node lookup … or keep canDrop descriptor-based and record
  /// why"): an UNDECLARED key has no map node of its own, and the
  /// candidate parent-capability derivation `parent.addChild &&
  /// !declared` is scratch-adjudicated WRONG — on this fixture the
  /// root answers `addChild: true` (its declared-absent `extra`
  /// is creatable) while `applyOperations` refuses the drop of
  /// the undeclared `/ghost` both ways: ABSENT it dies on the
  /// authorization stage's `Missing object key` veto (the batch
  /// reports invalid), STORED under the CLOSED root it is invisible to the
  /// authorized view and the batch validates invalid, so the
  /// map path would flip the pinned `canDrop('/ghost') == false` to a
  /// promise the write path refuses. `addChild` is the ADD vocabulary,
  /// not the drop one. The rule `_authorizeDrop` actually
  /// runs (undeclared, object parent, not read-only, secret gate,
  /// presence) is what the body below mirrors, so there is no second
  /// truth to drift from.
  bool canDrop(String path) {
    if (path.isEmpty) return false;
    if (!principal.has(AisetPermission.write)) return false;
    if (_nodeAtSafe(path) != null) return false; // declared keys use remove
    final snapshot = _snapshot;
    if (snapshot == null) return false;
    final split = _splitSafe(path);
    if (split == null) return false;
    final parent = _nodeAtSafe(split.parentPointer);
    if (parent == null) return false;
    if (parent.readOnly) return false;
    if (subtreeHasSecret(parent) && !principal.has(AisetPermission.editSecret)) return false;
    return _pathInAuthorizedView(snapshot, path);
  }

  /// Whether the principal holds [AisetPermission.write] at all — the
  /// document-level gate the Apply button renders against, kept
  /// separate from the per-path conjunctions above.
  bool get canWrite => principal.has(AisetPermission.write);

  /// Whether the principal holds [AisetPermission.validate].
  bool get canValidate => principal.has(AisetPermission.validate);

  // -- lifecycle ------------------------------------------------------------------

  /// Whether [dispose] ran.
  bool get isDisposed => _disposed;

  /// Releases the controller. The host owns the object (amendment 18:
  /// the widget never disposes a controller it was handed); after
  /// disposal every command throws, queries answer empty, and no
  /// notification fires.
  ///
  /// The 4f subscription is cancelled FIRST: a cancelled
  /// handle is never called again (`subscriptions.dart:72-74`), and a
  /// delivery already in flight sees [_disposed] and returns
  /// without touching the released state (amendment 9).
  @override
  void dispose() {
    if (_disposed) return;
    _subscription?.cancel();
    _subscription = null;
    _disposed = true;
    _snapshot = null;
    _treeCache = null;
    // Unlike [clearStaged] this drops EVERY staged operation,
    // submitted batches included: disposal releases the whole editor
    // state, it is not the user's Revert command, and no draft
    // command survives [_ensureOpen] to observe the difference.
    _staged.clear();
    _conflict = null;
    _lastValidation = null;
    super.dispose();
  }

  // -- internals -------------------------------------------------------------------

  /// The number of LEADING draft slots an [applyPending] call has
  /// submitted and not yet settled — the protection the draft
  /// commands (`removeStaged`, `clearStaged`) apply while an Apply is
  /// in flight (`proposal_1.md` item #2's "same boundary for
  /// Revert/remove during Apply").
  ///
  /// Each in-flight batch is a copy of the WHOLE draft taken at its
  /// submit time, and it stays the leading `batch.length` slots for
  /// the whole flight: [stageOperations] appends at the tail only,
  /// and both draft commands below refuse to touch a protected
  /// slot, so nothing before an unprotected slot ever
  /// shifts. The protected range is the union over the batches, the
  /// WIDEST submitted prefix (the batches nest: a later submitter
  /// copied every earlier slot too).
  ///
  /// Concurrent in-flight Applies are the rare shape here —
  /// the default editor's `_busy` gate blocks a second Apply tap,
  /// and the union is the conservative bound for a
  /// headless host that does not have that button.
  int get _submittedPrefixLength {
    var top = 0;
    for (final batch in _inFlightBatches) {
      if (batch.length > top) top = batch.length;
    }
    return top > _staged.length ? _staged.length : top;
  }

  /// Retires [submitted] — the batch one [applyPending] call stored —
  /// from the draft, and NOTHING else: an operation an edit staged
  /// during the await contributed stays pending, so [isDirty]
  /// and [stagedOperations] still report it (`proposal_1.md`
  /// item #2).
  ///
  /// Matching is by OCCURRENCE IDENTITY WITH MULTIPLICITY,
  /// never a positional prefix count of the live list and never a
  /// plain `remove` (`AisetOperation` has no value equality,
  /// and two const edits of the same value ARE one
  /// canonical instance): the batch copy holds the very
  /// element references the draft had at submit time, so the
  /// first `k` occurrences of each submitted instance — `k`
  /// the batch's own count of it — are exactly the batch's
  /// share of the draft, and any further occurrence of
  /// the same instance is a later edit that survives.
  void _retireSubmittedBatch(List<AisetOperation> submitted) {
    final outstanding = <AisetOperation, int>{};
    for (final operation in submitted) {
      outstanding[operation] = (outstanding[operation] ?? 0) + 1;
    }
    final kept = <AisetOperation>[];
    for (final operation in _staged) {
      final count = outstanding[operation] ?? 0;
      if (count > 0) {
        outstanding[operation] = count - 1;
        continue; // this occurrence was submitted: it retires with the batch
      }
      kept.add(operation);
    }
    _staged
      ..clear()
      ..addAll(kept);
  }

  /// The descriptor node at [path], or `null` for a malformed
  /// pointer. The core's own lookups THROW the typed failures
  /// (`Json5PathException`, `AisetVeto`); these queries are
  /// rendering hints, and a position that cannot be parsed
  /// addresses nothing — the fail-closed answer is `false`,
  /// never an exception inside a widget build.
  DescriptorNode? _nodeAtSafe(String path) {
    try {
      return descriptor.nodeAt(path);
    } on Object {
      return null;
    }
  }

  /// The container/token split of [path], or `null` for a malformed
  /// pointer (the same fail-closed rule as [_nodeAtSafe]).
  ({String parentPointer, String token})? _splitSafe(String path) {
    try {
      return splitPointer(path);
    } on Object {
      return null;
    }
  }

  /// The cached getTree snapshot's node at [path], or `null`
  /// when no map is cached or the map carries no node for that
  /// pointer (UI-1b). An UNDECLARED stored key is absent from the
  /// map by the serializer's own shape, which is why
  /// [canDrop] keeps its descriptor rule.
  AisetTreeNode? _nodeInCache(AisetTreeNode? root, String path) {
    if (root == null) return null;
    if (root.path == path) return root;
    return _descendCache(root, path);
  }

  /// The capabilities of the cached map node at [path], or `null` for
  /// an absent cache or node — the callers then answer from the
  /// compiled descriptor, the documented fallback of the absent
  /// cache (§D6 ESCALATE-1).
  AisetNodeCapabilities? _capsAt(AisetTreeNode? root, String path) =>
      _nodeInCache(root, path)?.capabilities;

  /// The ONE walk on the capability map: a depth-first search
  /// by the canonical pointer each [AisetTreeNode.path] carries (no
  /// pointer parsing, so a malformed path is simply
  /// not-in-the-map and the caller falls back). It is bounded by the
  /// fragment's node count — [AisetService.getTree] fetches the whole
  /// fragment by default (`path = ''` is the root), so until a
  /// per-fragment fetch exists the bound is the document's
  /// node count, once per query against the cached snapshot.
  static AisetTreeNode? _descendCache(AisetTreeNode node, String path) {
    for (final child in node.children ?? const <AisetTreeNode>[]) {
      if (child.path == path) return child;
      final found = _descendCache(child, path);
      if (found != null) return found;
    }
    for (final item in node.items ?? const <AisetTreeNode>[]) {
      if (item.path == path) return item;
      final found = _descendCache(item, path);
      if (found != null) return found;
    }
    return null;
  }

  /// Adopts a fresh capability map from [AisetService.getTree] into
  /// [_treeCache] (UI-1b). Called on the same await
  /// boundaries that populate [_snapshot] (load, reload, the
  /// applied-write and the uncertain-adopt refresh): the generation
  /// is bumped FIRST, so during the fetch the can* queries answer
  /// from the descriptor fallback rather than a map of the superseded
  /// snapshot, and a refresh that overlapped a newer snapshot mutation
  /// (its generation bump) is DISCARDED, never adopted late.
  ///
  /// The view order is the probe-documented fallback: the
  /// source view answers for a `readSource` principal; for one
  /// without it [AisetService.getTree] throws `FORBIDDEN` (its gate), so
  /// the effective view is retried — both views answer
  /// the SAME per-node capabilities. When NEITHER read is held the
  /// cache stays absent: a legitimate degraded state, and every
  /// can* query keeps answering from the compiled descriptor,
  /// the pre-UI-1b logic, unchanged as the fallback branch.
  Future<void> _refreshTreeCache() async {
    final generation = ++_treeCacheGeneration;
    _treeCache = null; // invalidate the superseded map synchronously
    AisetTreeNode? tree;
    try {
      // The SOURCE view is getTree's default; the comment
      // spells out which read the call asks for.
      tree = await service.getTree(documentId, principal: principal);
    } on Object {
      try {
        tree = await service.getTree(documentId,
            principal: principal, view: AisetTreeView.effective);
      } on Object {
        tree = null; // no tree read at all: the descriptor fallback answers
      }
    }
    if (generation == _treeCacheGeneration) _treeCache = tree;
  }

  /// The protection half of the remove/rename conjunction: the
  /// node exists, the write permission is held, and none of the
  /// descriptor restrictions the service applies refuses it.
  bool _protectionsAllowRemoval(String path) {
    final node = _nodeAtSafe(path);
    if (node == null) return false;
    if (!principal.has(AisetPermission.write)) return false;
    if (node.required || node.readOnly || node.hasConst) return false;
    if (node.secret && !principal.has(AisetPermission.editSecret)) return false;
    return !_isFixedDeclaredChild(path);
  }

  AisetPendingValidation _rememberValidation(AisetPendingValidation validation) {
    if (validationIsCurrent(validation)) {
      _lastValidation = validation;
      _notify();
    }
    return validation;
  }

  Future<void> _adoptCurrent() async {
    try {
      _snapshot = await service.load(documentId, principal: principal);
      // Same rule as the applied-write branch: the map is
      // refreshed only when the snapshot actually moved, and an
      // unchanged snapshot keeps its unchanged map.
      await _refreshTreeCache();
    } on AisetFailure {
      // The refresh itself failed; keeping the previous snapshot is
      // honest: it is still what the editor last SAW, and the next
      // command re-checks against the service either way.
    }
    _lastValidation = null;
    _notify();
  }

  void _notify() {
    if (_disposed) return;
    notifyListeners();
  }

  void _ensureOpen() {
    if (_disposed) {
      throw AisetFailure(
          AisetErrorCode.badRequest, 'This controller was disposed; construct a new one');
    }
  }

  /// Whether the snapshot is the FULLY withheld form the service
  /// builds when the document ROOT is an inaccessible secret
  /// (`AisetService._withheld`: absent trees + one `secret_redacted`
  /// report at the root pointer).
  static bool _withheldRoot(AisetSnapshot snapshot) =>
      isMissing(snapshot.storedTree) &&
      snapshot.issues.any((issue) => issue.rule == 'secret_redacted' && issue.path.isEmpty);

  /// Whether [path] exists in the CURRENT authorized value view —
  /// the presence the permission queries bind to, so a path the
  /// projection dropped is never reported removable. The value TREES
  /// answer presence for every principal; the raw
  /// `Json5Document` would THROW for exactly the principal whose
  /// projection set `rawSourceVisible: false` (the reason search
  /// walks the same trees — see the header of `search.dart`).
  ///
  /// A controller with no loaded snapshot has no view; nothing
  /// exists in no view.
  static bool _pathInAuthorizedView(AisetSnapshot? snapshot, String path) {
    if (snapshot == null) return false;
    if (path.isEmpty) return !isMissing(snapshot.storedTree);
    Object? node = snapshot.storedTree;
    for (final raw in path.substring(1).split('/')) {
      final String token;
      try {
        token = unescapePointerToken(raw);
      } on Object {
        return false; // a malformed escape addresses nothing
      }      if (node is Map) {
        if (!node.containsKey(token)) return false;
        node = node[token];
      } else if (node is List) {
        final index = int.tryParse(token);
        if (index == null || index < 0 || index >= node.length) return false;
        node = node[index];
      } else {
        return false;
      }
    }
    return !isMissing(node);
  }

  /// Whether the position is a secret this principal may NOT read: the
  /// compiler inherits `secret` into descendants, but a projection can
  /// also drop a position whose ancestor was the outermost secret
  /// node, so the prefix walk mirrors `AisetService._underSecretSubtree`.
  static bool _secretHiddenFrom(
      CompiledDescriptor descriptor, String path, Principal principal) {
    if (principal.has(AisetPermission.readSecret)) return false;
    final List<String> prefixes;
    try {
      prefixes = pointerPrefixes(path);
    } on Object {
      return false; // a malformed pointer hides nothing
    }
    for (final prefix in prefixes) {
      final node = descriptor.nodeAt(prefix);
      if (node != null && node.secret) return true;
    }
    return false;
  }

  /// Whether the node at [path] is a declared child of an object that
  /// governs no dynamic keys — the "fixed declared child" the service
  /// refuses to remove or rename.
  bool _isFixedDeclaredChild(String path) {
    final split = _splitSafe(path);
    if (split == null) return false;
    final parent = _nodeAtSafe(split.parentPointer);
    if (parent == null || parent.type != 'object') return false;
    return (parent.children?.containsKey(split.token) ?? false) &&
        parent.additionalChildren == null;
  }

  /// The `stored=`/`current=` revision token of a conflict failure
  /// detail, best effort; revision tokens are hashes, not values, so
  /// surfacing the parsed token in the conflict state is values-free
  /// (`SPEC.md` amendments 26 and 36).
  static String? _revisionTokenFromDetail(String? detail) {
    if (detail == null || detail.isEmpty) return null;
    final match = RegExp(r'(?:stored|current)=(\S+)').firstMatch(detail);
    return match?.group(1);
  }
}
