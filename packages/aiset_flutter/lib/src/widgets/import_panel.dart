import 'dart:async' show unawaited;

import 'package:aiset_core/aiset_core.dart'
    show
        ApplicationState,
        AisetErrorCode,
        AisetFailure,
        AisetImportDiff,
        AisetImportResult,
        AisetImportReview,
        AisetValidationResult,
        AisetWriteResult,
        ArrayMergeMode,
        LoadPreference,
        MergePreference;
import 'package:flutter/widgets.dart';

import '../../l10n/app_localizations.dart';
import '../controller/controller.dart';
import 'aiset_host_basics.dart' show chromeOf;
import 'chrome_tooltip.dart' show AisetChromeTip;
import 'theme_resolve.dart' show AisetPaint;

// The Import panel of the stage-4 merged-import flow
// (`proposal_stage4_service_operations.md` §D1, slice UI-4a; `SPEC.md`
// amendment 12 with `SPEC_.md` amendments 45 and 49) and its host seam.
//
// Like `export_panel.dart` this is a SIBLING file of `aiset_editor.dart`, not
// a `part`: it renders independently of an `AisetEditor`, and only `part`
// files share the library's private namespace, so the editor's
// `_FlatButton`/`_RawTextBody` are unreachable here. §D0 nonetheless MANDATES
// the shared scaffold, and `ui-r4b` (ruling `UIR4-F1`) puts that scaffold on
// the PRESENTATION side: `AisetChrome.presentPanel` supplies the title, the
// bounded scroll and the `panelClose` affordance, and this widget returns only
// the `import-panel` body. The seam's inline path issues the very
// `AisetEditorPanel(...)` call this `build` used to make with the same
// arguments, so a bare host's rendering is unchanged.
//
// The §D1 rules this file implements:
//
//  * **MERGED import only.** Every call is
//    `AisetService.importDocument` with its amendment-49 merge flags, and the
//    fixed `importMergeNote` says so: amendment 12's whole-document
//    REPLACEMENT import is explicitly not part of 4e-ui, so there is
//    deliberately no replace/merge mode switch here.
//  * **The library owns no I/O.** The source arrives only through the
//    host-injected [AisetImportSourceReader]; the panel never opens
//    a file, a clipboard or a browser picker, and it stores and displays
//    no host PATH — `AisetImportSourceResult.displayName` is an OPTIONAL label
//    and the source row is omitted entirely when the host shares none.
//  * **The state machine** `reading → reviewing → committing → finished` /
//    `refused(code)` (§D1) is entirely panel-local. `reviewing` runs the §4a
//    DRY RUN (`dryRun: true`), and EVERY flag change re-runs it: a
//    preview made with one flag set must never be committed under another, so
//    a flag change also DROPS the settled preview until the new one
//    answers. While a re-preview is in flight the panel paints the
//    `importPreviewing` line — the one place that busy word covers
//    both the dry run and the commit, because §D0's code-keyed refusal
//    channel means the phase itself is never a value the user needs
//    a separate string for.
//  * **CAS is the core's, the REVIEW is replayed.** The commit passes the
//    `AisetImportReview` token its own settled preview answered with, so the
//    core's conditional write expects the revision pair the USER reviewed —
//    never the pair the commit call happens to read
//    (`proposal_1.md` item 1). A `REVISION_CONFLICT` is therefore a VALUE,
//    painted as §D1's STALE-REVIEW rung with `importRefused` +
//    `importStaleReview` + the `importReloadReview` affordance. There is no
//    automatic re-commit anywhere in this file (amendment 8), and the source
//    TEXT the user picked is KEPT
//    across a stale review so the reload does not make them pick the file
//    again (§D1 state 3).
//  * **Advisory enablement is chrome only** (§D0, HUI-09). The commit
//    button pre-disables for `!canWrite`, and the visible
//    `importPermissionHint` line names the gap. The §4c/§49.4 secret gates
//    are NOT re-derived here — §D1 says the core decides them
//    authoritatively and the panel shows the `FORBIDDEN` /
//    `SECRET_ACCESS_DENIED` refusal honestly. Preservation is never silently
//    downgraded: the flag stays exactly as the user set it even when the
//    actor lacks `settings_read_secret`, and the core's refusal paints.
//  * **The amendment-49 §49.4 UI obligation.** The confirmation
//    names the active `(arrayMode, preserveLocalSecrets)` combination
//    verbatim — each enum's own wire `label` and the `on`/`off`
//    chrome word — so a user is never told a merged import preserved secrets
//    when the flag was off.
//  * **APP-01 honesty.** A stored commit whose application step failed reports
//    BOTH `importDone` and the error-colored `importApplyFailed`, derived from
//    the write's own `ApplicationState.applyFailed` — never relabeled a
//    cancelled import (amendment 26's code-keyed channel). A stored answer
//    refreshes the editor through the controller's own `reload()`
//    (amendment 8); a refusal or a zero-write answer does not, because
//    "nothing was overwritten" means the snapshot has not moved.
//  * **The preview never mutates the editor model** (§D1 affordance (b)):
//    this file calls `importDocument` and `controller.reload()` and
//    NOTHING else — no staging, no `applyOperations`, no direct commit surface
//    (IO-01/IO-05; `importDocument` owns the single write gate internally).
//  * **Close drops the buffers** (§D0). The picked source text, the preview
//    and the commit answer live only in this widget's `State`, so the owner
//    removing the widget on close guarantees no document-derived copy outlives
//    the panel. Because the `reader` is an EXTERNAL host await, every write
//    is additionally guarded by the panel-local [_generation] epoch: a
//    reply that raced a close cannot paint into a dead State, and a
//    `setState` is never scheduled while an external await is in flight (that
//    is what makes a close from inside the `onClose` callback safe).

/// Where a source copy is read from
/// (`proposal_stage4_service_operations.md` §D1, slice UI-4a).
///
/// Symmetric to `AisetExportSink`: the library stays platform-neutral and
/// never opens a file or a browser dialog itself. The host performs the
/// platform action — a native file picker, a drag-and-drop buffer, a
/// clipboard paste, an HTTP download, or a recovered copy used as the
/// source — and answers with an [AisetImportSourceResult].
///
/// Returning `null` is the USER CANCEL (`SPEC.md`
/// IO-06): nothing changes, no status error is painted and no state is
/// touched; the panel reports the cancel by asking its owner to close, which
/// tears the whole subtree down. A reader that THROWS is treated as a host
/// read failure and rendered by the §D0 refusal channel, never rethrown into
/// the widget tree.
typedef AisetImportSourceReader = Future<AisetImportSourceResult?> Function();

/// The source the [AisetImportSourceReader] hands the panel (§D1:
/// `{ text, displayName }`). [text] is the raw JSON5 source the core parses
/// and merges; [displayName] is the OPTIONAL human label the review
/// panel shows (a file name the host chooses to share). The library neither
/// stores nor resolves a path, so a host that shares no label gets no source
/// row at all rather than a synthesized one.
@immutable
class AisetImportSourceResult {
  /// Describes one picked source.
  const AisetImportSourceResult({required this.text, this.displayName});

  /// The raw JSON5 source text to merge into the saved document.
  final String text;

  /// The human label for the review panel, or `null` when the host
  /// shares none. It is a LABEL only: nothing resolves or stores it.
  final String? displayName;
}

/// The inline Import panel of §D1: the source label, the merge-flag
/// selectors, the pointer-only diff, the read-only merged-candidate view, the
/// §49.4 confirmation with the commit command, and the honest stale-review
/// and `apply_failed` rungs.
///
/// The panel reads [AisetEditorController.service],
/// [AisetEditorController.documentId] and
/// [AisetEditorController.principal] verbatim and re-derives no
/// authorization (HUI-09: the service checks every call again, and a missing
/// permission is a refusal the panel paints rather than a silent downgrade).
///
/// **State ownership** (§D0): the picked source, the preview and the commit
/// answer live only in this widget's `State`. The owner removes the widget on
/// close, so no document-derived copy outlives the panel; the next command
/// starts a fresh read.
///
/// ## Stable keys (for the panel tests and the host)
///
///  * `import-panel` — the body root.
///  * `import-reading` / `import-previewing` / `import-committing` — the
///    busy lines of the three in-flight phases.
  ///  * `import-source` — the `displayName` row; ABSENT when the host
  ///    shares no label (§D1: the library displays no path).
  ///  * `import-action-merge` — the row-3 merge-mode indicator naming the
  ///    action the review commits; `import-merge-note` — the fixed scope
  ///    sentence beside it. `import-diff-title` — the "what will change"
  ///    section; `import-secrets-title` + `import-secrets-outcome` —
  ///    the promoted "what happens to local secrets" section, spelled with
  ///    the same verbatim `label = on/off` shape as the confirmation.
  ///  * `import-flags-title`, `import-candidate-title` — the remaining
  ///    section heads; `import-show-details-toggle` — the labeled
  ///    control that reveals/hides the raw candidate (the candidate rows
  ///    exist ONLY while it is expanded).

///  * `import-flag-chip-<fieldShortName>-<value label>` — one chip per flag
///    value, where the value label is the enum's own core
///    `label` (`base`/`update`, `replace`/`both`/`object`,
///    `loaded`/`existing`) or the `importValueOn`/`importValueOff` chrome
///    word for `preserve`: `import-flag-chip-preference-base`,
///    `…-preference-update`, `…-arrayMode-replace`, `…-arrayMode-both`,
///    `…-arrayMode-object`, `…-loadPreference-loaded`,
///    `…-loadPreference-existing`, `…-preserve-on`, `…-preserve-off`.
///    The row wrappers are `import-flag-<fieldShortName>` and their
///    label cells `import-flag-label-<fieldShortName>`.
///  * `import-diff-row-<i>` — one pointer row; `import-diff-empty`
///    when the diff decided nothing.
///  * `import-candidate-body` — the read-only merged text; `import-candidate-hidden`
///    when the SEC-01 projection withholds it.
///  * `import-confirm` — the §49.4 confirmation line;
///    `import-commit-button` — the commit command;
///    `import-permission-hint` — the visible disabled-commit explanation.
///  * `import-refused` — the `importRefused` + stable-code line;
///    `import-stale-review` + `import-reload-review` — §D1's stale rung;
///    `import-done` + `import-apply-failed` — APP-01's honest pair.
class ImportPanel extends StatefulWidget {
  /// Builds the Import panel BODY over [controller]'s document and actor,
  /// reading the source through the host's [reader].
  ///
  /// `ui-r4b` (ruling `UIR4-F1`): the title and the close affordance belong to
  /// the presentation (`AisetChrome.presentPanel`), not to this
  /// widget.
  const ImportPanel({
    super.key,
    required this.controller,
    required this.reader,
    this.onClose,
  });

  /// The editor whose document is imported; its service, document id and
  /// actor are used as-is.
  final AisetEditorController controller;

  /// The host's source seam. The panel never reads anywhere else,
  /// and with no reader wired the owner keeps the toolbar command disabled
  /// (§D0: no seam, no fake).
  final AisetImportSourceReader reader;

  /// The owner's DISMISSAL channel, which is NOT a button any more
  /// (`ui-r4b`, ruling `UIR4-F1`: the close affordance belongs to the
  /// presentation, i.e. to `AisetChrome.presentPanel`). It stays
  /// because it is the one thing the panel has to be able to do to its
  /// owner from the inside: report the IO-06 user CANCEL, which [_read]
  /// fires once when the host reader answers `null`
  /// (§D1: "the panel reports the cancel by asking its owner to close").
  /// The editor routes it to [_closeImport], which also drops the
  /// §D4 handed-over recovered copy.
  final VoidCallback? onClose;

  @override
  State<ImportPanel> createState() => _ImportPanelState();
}

/// The §D1 state machine. `null` is the cancelled shape: the panel then
/// paints no body line at all, because a cancel is not an error (IO-06).
enum _ImportPhase {
  /// §D1 state 1: the host reader is in flight.
  reading,

  /// §D1 state 2: the panel holds the source and the §4a dry-run preview
  /// governs what is on screen.
  reviewing,

  /// §D1 state 3: the real commit is in flight.
  committing,

  /// §D1 state 4: the commit answered with no failure.
  finished,

  /// The `refused(code)` rung: a host read failure, a core
  /// refusal value, or the stale-review case.
  refused,
}

class _ImportPanelState extends State<ImportPanel> {
  // -- panel-local state (the §D1 flow) ------------------------------------

  /// The panel-local fetch epoch (the 4d generation guard, generalized by
  /// §D0): bumped on dispose so a reply from an external host await — the
  /// `reader`, a service call, or a `reload()` — can never write into a
  /// State that is going away or superseded.
  int _generation = 0;

  /// The current state of the §D1 machine, or `null` after a user
  /// cancel. `initState` assigns the first value directly because
  /// `setState` there is illegal.
  _ImportPhase? _phase;

  /// The source the host answered with. It is KEPT across a stale review so
  /// "Reload & review again" re-previews the SAME text instead of making
  /// the user pick again (§D1 state 3).
  AisetImportSourceResult? _source;

  /// The last DRY-RUN answer — what the commit button currently offers.
  /// `null` while no preview has settled, which is what makes a stale or
  /// absent preview uncommittable.
  AisetImportResult? _preview;

  /// The real commit's answer, set only by the `committing → finished`
  /// transition.
  AisetImportResult? _final;

  /// Why the panel refuses: a host read failure or a core refusal VALUE. A
  /// refusal never throws into the widget tree (§D0).
  AisetFailure? _failure;

  /// Finding T4-01 (CRITICAL, `SPEC.md` §D0 generation rule): the
  /// revision the CURRENT preview was computed against.
  /// A preview is a function of (source text, flags,
  /// the base at preview time). ANY path that moves
  /// the base under this panel (external commit adopted
  /// by the controller, a same-window toolbar Apply
  /// of a staged draft while the review is open, a Doctor
  /// Apply, or any future path) makes the shown
  /// candidate and the pending commit DIFFER.
  /// Since `proposal_1.md` item 1 the DIFFERENT
  /// candidate is never silently stored: the commit
  /// replays the preview's `AisetImportReview`, so a
  /// base that moved answers `REVISION_CONFLICT` and
  /// writes nothing. The core contract is the authority;
  /// the listener below is the USER-VISIBILITY half
  /// that keeps the shown review honest instead of letting the
  /// user confirm bytes that are already stale.
  ///
  /// The listener still matters, because
  /// the controller does NOT observe every base move
  /// identically: `_onExternalChange` returns without re-reading while
  /// a draft is staged, so a same-service commit under a
  /// dirty draft leaves the cached snapshot unmoved and
  /// this listener blind. That is exactly the window
  /// the core binding closes (see
  /// `editor_ui4a_import_review_binding_test`), and the
  /// pair of mechanisms is what makes the
  /// review trustworthy: this listener re-previews what
  /// it can see, the core refuses what it cannot.
  ///
  /// Why a listener on the panel and not only
  /// the `externalRefreshCount` trigger in
  /// `aiset_editor.dart:_trackExternalRefresh`:
  /// that counter bumps ONLY on the external path (a
  /// self-initiated commit is intentionally
  /// not counted — the reviewer and the tester
  /// both verified the amendment-8 draft-isolation
  /// rules that make that correct). But the base move is
  /// a fact for the panel's buffer REGARDLESS of which
  /// path moved it. This is the §D0 "close or refetch" rule
  /// applied to a panel that can REFETCH (its source is
  /// already in `_source`, its flags are in local state, and
  /// re-previewing is what `_flagChanged` already does when
  /// the flags move). External moves additionally CLOSE
  /// the panel (the editor's `_closeNonRefetchablePanels`
  /// handles that path); this listener is the
  /// SELF-MOVE half that the counter alone cannot see.
  String? _previewedBaseRev;

  // -- the §49 merge flags (Layer 1 + Layer 2 knobs) -------------------------

  /// Who wins a collision: `base` (the default) or `update`.
  MergePreference _preference = MergePreference.base;

  /// How two arrays under one key combine: `replace` (the default),
  /// `both` or `object`.
  ArrayMergeMode _arrayMode = ArrayMergeMode.replace;

  /// Which document is the merge `base`: the stored one (`loaded`, the
  /// default) or the incoming one (`existing`).
  LoadPreference _loadPreference = LoadPreference.loaded;

  /// The amendment-49 Layer-2 pass: keep existing LOCAL secrets
  /// instead of overwriting them. OFF by default (§D1), and never silently
  /// downgraded when the actor may not read a secret (§49.4).
  bool _preserveLocalSecrets = false;

  // -- the review-body view state (`proposal_1.md` row 3) ---------

  /// Whether the raw merged-JSON candidate is on screen. The review opens
  /// COLLAPSED (`false`) so a reviewer reads the source, the action, the
  /// affected pointers and the local-secret outcome FIRST, and reaches the
  /// raw bytes only through the labeled **Show details** control.
  ///
  /// This is PURELY LOCAL VIEW STATE, and that is an acceptance-critical
  /// constraint (`proposal_1.md` 119-121: "opening details must not reset the
  /// draft or focus"): [_toggleDetails] flips this one field and calls
  /// `setState` and NOTHING else. It does not bump [_generation],
  /// does not drop or re-run [_preview], does not touch the merge
  /// flags, does not call the service or the controller, and
  /// therefore cannot rebuild the review from scratch or
  /// move focus out of whatever the user was editing elsewhere in the
  /// editor.
  bool _showDetails = false;

  @override
  void initState() {
    super.initState();
    // §D0: opening IS a fetch. The read is not awaited: the host seam
    // may answer after the panel is gone, and the generation guard is
    // what makes that reply harmless.
    _phase = _ImportPhase.reading;
    // Finding T4-01: listen for ANY base move. The editor's
    // `_trackExternalRefresh` closes the panel on an EXTERNAL
    // commit (the buffer is non-refetchable then);
    // that path is unaffected here. What this
    // listener catches is the move the counter CANNOT see — a
    // same-window toolbar Apply, or a Doctor repair, that rewrites
    // the document under an open review while `externalRefreshCount`
    // stays put. Without this the review silently re-bases on commit
    // (the tester's Z2a). `removeListener` runs in `dispose`.
    _editor.addListener(_onEditorChanged);
    unawaited(_read(_generation));
  }

  @override
  void dispose() {
    _editor.removeListener(_onEditorChanged);
    _generation++;
    super.dispose();
  }

  AisetEditorController get _editor => widget.controller;

  /// Finding T4-01: a base move while the panel is in `reviewing`
  /// SUPERSEDES the settled preview, exactly as a flag change
  /// does (`_flagChanged` re-runs the dry run for the same
  /// reason). The re-preview keeps the source and the
  /// flags the user chose — §D1's "reload & review again
  /// keeps the source" rule, applied to a base that moved rather
  /// than a commit that lost a CAS. A
  /// non-`reviewing` phase needs nothing: `committing` re-reads
  /// under the core's own write gate, `finished`/`refused`
  /// describe the answer at their revision and are not
  /// silently re-run (that would be a surprise
  /// re-commit). A move whose revision equals the
  /// one the preview was taken at is a no-op, so the
  /// self-echo of our own commit (which notifies) does not
  /// loop.
  void _onEditorChanged() {
    if (!mounted) return;
    if (_phase != _ImportPhase.reviewing) return;
    final rev = _editor.snapshot?.sourceRevision;
    if (rev == null || rev == _previewedBaseRev) return;
    final generation = ++_generation;
    setState(() {
      _preview = null; // the buffer belongs to the superseded base
      _failure = null;
    });
    unawaited(_runPreview(generation));
  }

  /// Writes [update] only while this State is still mounted and [generation]
  /// is current (§D0's generation guard: a reply that raced a close is
  /// dropped, and no `setState` is scheduled across an external await
  /// that has since completed into a dead State).
  void _apply(int generation, void Function() update) {
    if (!mounted || generation != _generation) return;
    setState(update);
  }

  /// §D1's "the preview produced a valid candidate". The core answers every
  /// refusal with `failure` set and (for a refusal) no candidate; reading
  /// `validation` as well keeps the honest shape that a preview without a
  /// settled candidate is never committable.
  bool get _previewIsValid {
    final AisetImportResult? preview = _preview;
    if (preview == null || preview.failure != null) return false;
    final AisetValidationResult? validation = preview.validation;
    return preview.candidateText != null &&
        (validation == null || validation.valid);
  }

  /// The §D1 confirmation gate: a settled valid preview, nothing
  /// in flight, and an actor that may write the document. The secret gates of
  /// §4c/§49.4 are deliberately NOT re-derived here — the core decides them
  /// authoritatively and the panel paints the refusal.
  bool get _canCommit =>
      _phase == _ImportPhase.reviewing &&
      _previewIsValid &&
      _editor.canWrite;

  /// §D0: the advisory gap this panel names out loud with a VISIBLE
  /// line. A commit needs `settings_write` and the button
  /// pre-disables for its absence — the ONLY guess the
  /// panel makes, because it is the one the `importPermissionHint`
  /// text states. The secret gates of §4c/§49.4 are NOT pre-disabled or
  /// pre-named here: §D1 forbids downgrading a preserve request
  /// silently OR loudly on a guess, so the panel lets the commit run and
  /// paints the core's `FORBIDDEN`/`SECRET_ACCESS_DENIED` refusal value
  /// honestly (HUI-09: the core stays the final authority).
  ///
  /// The line renders ONLY while a settled review is on
  /// screen: during a transient re-preview there is nothing disabled to
  /// explain, and a refusal names its own code instead.
  bool get _permissionHintNeeded =>
      _phase == _ImportPhase.reviewing && _preview != null && !_editor.canWrite;

  // -- the §D1 commands ------------------------------------------------------

  /// §D1 state 1: ask the host for a source. A thrown host failure and a
  /// `null` reply (the IO-06 cancel) are both terminal, and neither
  /// touches the document.
  Future<void> _read(int generation) async {
    final AisetImportSourceResult? picked;
    try {
      picked = await widget.reader();
    } on Object catch (error) {
      // A host read failure is RENDERED, never rethrown into the widget tree
      // (§D0). The panel has no code of the host's own, so the stable
      // `STORAGE_ERROR` names a source-read failure and the host's exception
      // TYPE is the detail — no message text, no path.
      _apply(generation, () {
        _failure = AisetFailure(
            AisetErrorCode.storageError, 'The import source could not be read',
            detail: error.runtimeType.toString());
        _phase = _ImportPhase.refused;
      });
      return;
    }
    if (picked == null) {
      // IO-06: the user cancelled. Not an error: no refusal line, no
      // status, no state touched — the panel clears its phase and asks its
      // owner to close, which is how a cancel is reported. `onClose` is
      // called OUTSIDE any `setState`, so an owner that removes this
      // widget from inside it cannot trip "setState() called during
      // build".
      _apply(generation, () {
        _phase = null;
        _source = null;
        _preview = null;
        _final = null;
        _failure = null;
      });
      widget.onClose?.call();
      return;
    }
    _apply(generation, () {
      _source = picked;
      _preview = null;
      _final = null;
      _failure = null;
      _phase = _ImportPhase.reviewing;
    });
    await _runPreview(generation);
  }

  /// §D1 state 2: the §4a DRY RUN over the held source with the current
  /// flags. `validate` is the core's dry-run gate and the service
  /// checks it; the panel checks nothing itself.
  Future<void> _runPreview(int generation) async {
    final AisetImportSourceResult? source = _source;
    if (source == null) return;
    // Finding T4-01: the base this preview is made against, captured
    // BEFORE the await. If the base moves DURING the dry run, the
    // controller notifies, `_onEditorChanged` bumps the generation and
    // re-previews, and this reply is dropped by `_apply`'s guard — so
    // `_previewedBaseRev` only ever records a base that was current
    // for the whole measured preview.
    final String? baseRev = _editor.snapshot?.sourceRevision;
    final AisetImportResult result = await _editor.service.importDocument(
      _editor.documentId,
      source.text,
      principal: _editor.principal,
      preference: _preference,
      arrayMode: _arrayMode,
      loadPreference: _loadPreference,
      preserveLocalSecrets: _preserveLocalSecrets,
      dryRun: true,
    );
    _apply(generation, () {
      _preview = result;
      _previewedBaseRev = baseRev;
      _failure = result.failure;
      // A settled valid preview STAYS in `reviewing` so the review body and
      // the commit offer are on screen; a refusal moves to `refused`.
      _phase =
          result.failure != null ? _ImportPhase.refused : _ImportPhase.reviewing;
    });
  }

  /// §D1 state 3: the real commit — the SAME argument set with only
  /// `dryRun` flipped, PLUS the `AisetImportReview` token the settled
  /// preview answered with. That token carries the revision pair the
  /// preview read, so the core's conditional write expects the revision
  /// the user actually reviewed and a store that moved since the preview
  /// answers `REVISION_CONFLICT` as a value (item 1). The commit reads the
  /// token only from a still-settled `_preview`; a preview that never
  /// settled or was superseded has nothing to commit (`_canCommit`).
  Future<void> _commit() async {
    final AisetImportSourceResult? source = _source;
    if (source == null) return; // No source, no commit offer.
    // The reviewed identity, captured from the settled preview
    // BEFORE the await (finding T4-01's generation rule: the buffer
    // belongs to the base it was measured against).
    final AisetImportReview? reviewed = _preview?.review;
    final int generation = _generation;
    setState(() {
      _phase = _ImportPhase.committing;
      _failure = null;
    });
    final AisetImportResult result = await _editor.service.importDocument(
      _editor.documentId,
      source.text,
      principal: _editor.principal,
      preference: _preference,
      arrayMode: _arrayMode,
      loadPreference: _loadPreference,
      preserveLocalSecrets: _preserveLocalSecrets,
      review: reviewed,
      // `dryRun` is omitted: its default is `false`, the commit.
    );
    final bool stored = result.stored;
    _apply(generation, () {
      _final = result;
      _preview = null;
      _failure = result.failure;
      _phase =
          result.failure != null ? _ImportPhase.refused : _ImportPhase.finished;
    });
    if (stored) {
      // §D1 state 4: a STORED import refreshes the editor through the
      // controller's own reload affordance (amendment 8). A refusal
      // or a zero-write answer does NOT: "nothing was overwritten" means the
      // snapshot has not moved. Fired once here, never from `build`,
      // so the refresh cannot run twice.
      unawaited(_editor.reload());
    }
  }

  /// §D1 state 3's stale rung: reread the document and re-review the KEPT
  /// source. No automatic re-commit exists or is offered anywhere (§D1,
  /// amendment 8).
  Future<void> _reloadAndReview() async {
    final int generation = _generation;
    setState(() {
      _preview = null;
      _failure = null;
      _phase = _ImportPhase.reviewing; // Paints `importPreviewing`.
    });
    await _editor.reload();
    // The reload is a host-visible await too: the panel may have closed under
    // it, and its buffers must not be repopulated after it is gone.
    if (!mounted || generation != _generation) return;
    // §D1: the source TEXT the user selected is kept in the panel
    // buffer, so this re-runs the PREVIEW against the fresh snapshot
    // instead of re-opening the host's picker.
    await _runPreview(generation);
  }

  /// §D1's "flag change re-runs the preview": the settled preview is dropped
  /// with the old flag set (so no commit can offer it — the panel returns to
  /// the `importPreviewing` line until the new dry run answers) and a
  /// fresh preview runs with the new one.
  void _flagChanged(void Function() update) {
    // Finding RV-05: a flag change SUPERSEDES the in-flight preview
    // exactly like §D0's generation rule elsewhere in this panel (the
    // LKG `_retry`, this file's `dispose`). Bumping the epoch FIRST drops
    // any reply to the PREVIOUS flag set, so two rapid changes can
    // never let the older dry run paint over the newer one. Without the
    // bump both dry runs share one generation and a late stale reply could
    // show the wrong flags' diff/candidate.
    final generation = ++_generation;
    setState(() {
      update();
      _preview = null;
      _final = null;
      _failure = null;
      _phase = _ImportPhase.reviewing;
    });
    unawaited(_runPreview(generation));
  }

  /// The **Show details** command (`proposal_1.md` visual review row 3):
  /// flips [_showDetails] and repaints. Deliberately the SMALLEST possible
  /// state change — no generation bump, no preview drop, no flag write, no
  /// service or controller call — because row 3's constraint
  /// (`proposal_1.md` 119-121) is that opening or closing the details
  /// never resets the draft, the reviewed candidate, or the
  /// focus. The settled [_preview] is READ, never re-derived, so the
  /// revealed raw JSON is exactly the bytes the current review already
  /// answered with.
  void _toggleDetails() {
    setState(() => _showDetails = !_showDetails);
  }

  @override
  Widget build(BuildContext context) {
    final chrome = chromeOf(context);
    final _ImportPhase? phase = _phase;
    // The IO-06 cancel shape renders NO panel body at all — no
    // `import-panel` subtree, no line, nothing — because a cancel is not a
    // state the user is told about. The owner's `onClose` (fired from
    // [_read]) is what removes the widget; until the owner does, this empty
    // body is the honest rendering of "nothing happened".
    if (phase == null) {
      // The cancel is the EMPTY BODY: the presentation around it
      // (the scaffold on the inline path, the surface on a floating one) is
      // the owner's, and it goes away with the owner's `onClose`
      // that [_read] fired for exactly this case.
      return const SizedBox.shrink();
    }
    // ui-r4b (`UIR4-F1`): the BODY only — the scaffold belongs to whoever
    // presents this through `AisetChrome.presentPanel`.
    return Column(
      key: const ValueKey<String>('import-panel'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (phase == _ImportPhase.reading)
          _ImportLine(keyName: 'import-reading', text: chrome.importReading),
        // §D1 state 2 with the dry run in flight (the first review OR a
        // flag-change re-preview): the review body is not yet
        // knowable, so the busy line is the panel's answer. The
        // flag rows and commit offer appear ONLY with a settled preview —
        // a flag set that was never reviewed can never be committed.
        if (phase == _ImportPhase.reviewing && _preview == null)
          _ImportLine(
              keyName: 'import-previewing', text: chrome.importPreviewing),
        if (phase == _ImportPhase.reviewing && _preview != null)
          ..._reviewBody(chrome),
        // COMMITTING has no chrome resource of its own in the shipped ARB
        // set and UI-4a adds none, so the generic in-flight word
        // `importPreviewing` is reused rather than inventing a literal.
        if (phase == _ImportPhase.committing)
          _ImportLine(
              keyName: 'import-committing', text: chrome.importPreviewing),
        if (phase == _ImportPhase.refused) ..._refusalBody(chrome),
        if (phase == _ImportPhase.finished) ..._outcomeBody(chrome),
      ],
    );
  }

  /// The §D1 review body, in the order `proposal_1.md` visual review row 3
  /// asks for: the source, the ACTION this review commits (a
  /// merge, never a replacement), what will CHANGE (the pointer diff), what
  /// happens to LOCAL SECRETS, the merge options beside their labels, the raw
  /// JSON candidate COLLAPSED behind a labeled **Show details** control, and
  /// finally the active array/secret recap with the commit command
  /// (§D1's confirmation stays at the END).
  List<Widget> _reviewBody(AppLocalizations chrome) {
    final paint = AisetPaint.of(context);
    final AisetImportResult preview = _preview!;
    final String? name = _source?.displayName;
    final AisetImportDiff diff = preview.diff;
    // One running index across all three lists, so every row key
    // is unique. Pointers only — the core's diff carries no values and the
    // panel claims no per-pointer value view (§4a, §D1).
    final rows = <(String, String)>[
      for (final pointer in diff.added) (pointer, chrome.importDiffAdded),
      for (final pointer in diff.changed) (pointer, chrome.importDiffChanged),
      for (final pointer in diff.removed) (pointer, chrome.importDiffRemoved),
    ];
    return [
      // 1. The picked source, as a LABEL only. With no displayName the row is
      //    omitted entirely: the library stores and displays no path (§D1).
      if (name != null)
        _ImportLine(keyName: 'import-source', text: '${chrome.importSourceLabel}: $name'),
      // 2. The ACTION under review, named out loud (row 3: "distinguish the
      //    sample import from a replacement"). The fixed
      //    `importMergeNote` scope sentence stays beside it because it says
      //    the OTHER half — that replacement is not offered here at all —
      //    while `importActionMerge` names what this command DOES.
      _ImportLine(
        keyName: 'import-action-merge',
        text: chrome.importActionMerge,
        color: paint.primaryText,
      ),
      _ImportLine(keyName: 'import-merge-note', text: chrome.importMergeNote),
      // 3. WHAT WILL CHANGE: the pointer diff, promoted ahead of the
      //    options and the raw candidate (row 3).
      _SectionHeader(keyName: 'import-diff-title', label: chrome.importDiffTitle),
      if (rows.isEmpty)
        _ImportLine(keyName: 'import-diff-empty', text: chrome.importDiffEmpty),
      for (var index = 0; index < rows.length; index++)
        _ImportLine(
          keyName: 'import-diff-row-$index',
          text: '${rows[index].$1}  ${rows[index].$2}',
        ),
      // 4. WHAT HAPPENS TO LOCAL SECRETS (row 3): the secret half of the §49.4
      //    policy, promoted so the reviewer reads the consequence BEFORE the
      //    raw blob. The wording is the same verbatim
      //    `label = on/off` spelling the confirmation uses — never a
      //    paraphrase of the flag (§49.4).
      _SectionHeader(
          keyName: 'import-secrets-title', label: chrome.importSecretsOutcome),
      _ImportLine(
        keyName: 'import-secrets-outcome',
        text: '${chrome.importPreserveLabel} = '
            '${_preserveLocalSecrets ? chrome.importValueOn : chrome.importValueOff}',
      ),
      // 5. The four merge flags (§D1 state 2's "the active flags"). Each
      //    `_flagRow` paints its label cell and its chip group in ONE Row,
      //    which is row 3's "keep merge options near their labels".
      _SectionHeader(keyName: 'import-flags-title', label: chrome.importFlagsTitle),
      _flagRow<MergePreference>(
        fieldShortName: 'preference',
        label: chrome.importPrefLabel,
        values: MergePreference.values,
        current: _preference,
        valueLabel: (value) => value.label,
        onSelect: (value) => _flagChanged(() => _preference = value),
      ),
      _flagRow<ArrayMergeMode>(
        fieldShortName: 'arrayMode',
        label: chrome.importArrayModeLabel,
        values: ArrayMergeMode.values,
        current: _arrayMode,
        valueLabel: (value) => value.label,
        onSelect: (value) => _flagChanged(() => _arrayMode = value),
      ),
      _flagRow<LoadPreference>(
        fieldShortName: 'loadPreference',
        label: chrome.importLoadPrefLabel,
        values: LoadPreference.values,
        current: _loadPreference,
        valueLabel: (value) => value.label,
        onSelect: (value) => _flagChanged(() => _loadPreference = value),
      ),
      // `preserveLocalSecrets` is the two-state toggle: the chip pair is the
      // `on`/`off` chrome words, never a Material switch (there is none in
      // `package:flutter/widgets.dart`, and amendment 17 forbids requiring
      // one). The chip is always enabled: turning preserve ON
      // without `settings_read_secret` is allowed and the CORE refuses with
      // `FORBIDDEN` (§49.4, "preservation is never silently downgraded").
      _flagRow<bool>(
        fieldShortName: 'preserve',
        label: chrome.importPreserveLabel,
        values: const [true, false],
        current: _preserveLocalSecrets,
        valueLabel: (value) => value ? chrome.importValueOn : chrome.importValueOff,
        onSelect: (value) => _flagChanged(() => _preserveLocalSecrets = value),
      ),
      // 6. §D1 affordance (a): the raw merged candidate, now behind
      //    the labeled **Show details** toggle (row 3: "raw JSON under Show
      //    details"), so it is the LAST thing the reviewer reads
      //    rather than the biggest thing on screen. The control is real text
      //    that flips its own wording (`proposal_1.md` 119-120: no icon-only
      //    controls), and the reveal keeps the established pair of
      //    renderings: the SEC-01-projected text when the principal may
      //    read it, `import-candidate-hidden` when the projection
      //    withholds it (absence is reported, never invented).
      Padding(
        padding: EdgeInsets.only(top: paint.spacing.micro),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: _ImportButton(
            label: _showDetails
                ? chrome.importHideDetails
                : chrome.importShowDetails,
            keyName: 'import-show-details-toggle',
            onTap: _toggleDetails,
          ),
        ),
      ),
      if (_showDetails) ...[
        _SectionHeader(
            keyName: 'import-candidate-title', label: chrome.importCandidateTitle),
        if (preview.candidateText case final String candidate)
          _CandidateBody(keyName: 'import-candidate-body', text: candidate)
        else
          _ImportLine(
              keyName: 'import-candidate-hidden', text: chrome.importCandidateHidden),
      ],
      // 7. The confirmation and the commit command — §49.4's active
      //    array/secret recap stays VISIBLE immediately above the commit
      //    even though the secret half also reads earlier (row 3
      //    acceptance: "before committing, a reviewer must still see the
      //    active array/secret policy").
      Padding(
        padding: EdgeInsets.only(top: paint.spacing.rowGap),
        child: Semantics(
          key: const ValueKey<String>('import-confirm'),
          container: true,
          child: Text(
            // The §49.4 mandatory verbatim naming of the ACTIVE
            // `(arrayMode, preserveLocalSecrets)` combination: each
            // enum's own wire label and the `on`/`off` chrome word, never a
            // paraphrase.
            '${chrome.importArrayModeLabel} = ${_arrayMode.label}; '
            '${chrome.importPreserveLabel} = '
            '${_preserveLocalSecrets ? chrome.importValueOn : chrome.importValueOff}',
            style: paint.typography.caption
                .merge(TextStyle(color: paint.secondaryText)),
          ),
        ),
      ),
      Padding(
        padding: EdgeInsets.only(top: paint.spacing.micro),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: _ImportButton(
            label: chrome.importCommitButton,
            keyName: 'import-commit-button',
            hint: chrome.hintImport,
            onTap: _canCommit ? _commit : null,
          ),
        ),
      ),
      // A disabled affordance explains itself with a VISIBLE line (amendment
      // 40), never a tooltip: a tooltip needs an Overlay and §D0 keeps the
      // package route- and overlay-free.
      if (_permissionHintNeeded)
        _ImportLine(
            keyName: 'import-permission-hint', text: chrome.importPermissionHint),
    ];
  }

  /// The §D0 refusal rung: `importRefused` with the stable code (core data,
  /// never chrome), plus §D1 state 3's stale-review pair when the code says
  /// the document moved underneath the review, plus §D1 state 2's issue
  /// list when the source itself does not validate.
  List<Widget> _refusalBody(AppLocalizations chrome) {
    final AisetFailure? failure = _failure;
    if (failure == null) return const <Widget>[];
    final bool stale = failure.code == AisetErrorCode.revisionConflict;
    final bool invalid = failure.code == AisetErrorCode.validationError;
    return [
      // The stable code is the pipeline's own value (amendment 26's
      // code-keyed channel), so it needs no chrome resource of its own.
      _ImportLine(
          keyName: 'import-refused', text: '${chrome.importRefused}: ${failure.code}'),
      if (stale) ...[
        // §D1: "the document changed while you reviewed — reread and review
        // again, nothing was overwritten". Nothing was staged, nothing was
        // retried, and the picked source stays in the buffer.
        _ImportLine(keyName: 'import-stale-review', text: chrome.importStaleReview),
        Padding(
          padding:
              EdgeInsets.only(top: AisetPaint.of(context).spacing.rowGap),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: _ImportButton(
              label: chrome.importReloadReview,
              keyName: 'import-reload-review',
              hint: chrome.importReloadReview,
              onTap: _reloadAndReview,
            ),
          ),
        ),
      ],
      if (invalid)
        // Finding T4-04 (§D1 state 2): an invalid source is a refusal,
        // and the refusal must carry WHAT was invalid — the preview's
        // validation issues, which the dry run answers in
        // `_preview.validation` (core data, values-free: rule names,
        // pointers and the validator's own reason). One line per
        // issue, the same chrome-free pattern as the `import-refused`
        // line above. A source that fails to validate is NOT stale,
        // so the reload pair above does not apply: the user picks
        // another source (re-reading the document would change
        // nothing about an invalid incoming copy).
        ..._validationIssueLines(chrome),
    ];
  }

  /// The refused validation's issue rows (finding T4-04): the
  /// preview's own `AisetValidationResult.issues` — the
  /// `validation` the core attaches even to a VALIDATION_ERROR
  /// refusal — one `_ImportLine` per issue. The text is entirely
  /// core data (`rule`, `path`, `message`), so no new ARB key is
  /// needed, mirroring the `import-refused` line. An absent preview/validation
  /// (e.g. the FORBIDDEN-shaped early refusals carry no
  /// `validation` at all) honestly renders nothing here: the
  /// `import-refused` code line above is the whole answer
  /// for those.
  List<Widget> _validationIssueLines(AppLocalizations chrome) {
    final issues = _preview?.validation?.issues;
    if (issues == null || issues.isEmpty) return const <Widget>[];
    final paint = AisetPaint.of(context);
    return [
      for (final issue in issues.indexed)
        _ImportLine(
          keyName: 'import-issue-${issue.$1}',
          text: '${issue.$2.path.isEmpty ? chrome.labelRoot : issue.$2.path} '
              '${issue.$2.rule}: ${issue.$2.message}',
          color: paint.error,
        ),
    ];
  }

  /// §D1 state 4: the committed-import line, plus APP-01's honest second
  /// line when the store took the bytes and the application step failed.
  List<Widget> _outcomeBody(AppLocalizations chrome) {
    final paint = AisetPaint.of(context);
    final AisetImportResult result = _final!;
    final AisetWriteResult? write = result.write;
    return [
      if (result.stored) _ImportLine(keyName: 'import-done', text: chrome.importDone),
      // Amendment 26 / APP-01: a stored-then-failed application is an
      // ERROR-class line naming the state, and the document itself REMAINS
      // saved — the `importDone` line above stays.
      if (write?.applicationState == ApplicationState.applyFailed)
        _ImportLine(
          keyName: 'import-apply-failed',
          text: chrome.importApplyFailed,
          color: paint.error,
        ),
    ];
  }

  /// One merge-flag selector row: the label on the left, then one chip per
  /// enum value (or the two-state on/off pair for `preserve`). See the class
  /// doc of [ImportPanel] for the key scheme.
  ///
  /// A chip is a `Semantics(button, selected)` so a test reads the selection
  /// without geometry. The active chip paints `paint.accent` and an inactive
  /// one `paint.secondaryText` (S4f: accent is reserved for interactive
  /// affordances).
  Widget _flagRow<T>({
    required String fieldShortName,
    required String label,
    required List<T> values,
    required T current,
    required String Function(T value) valueLabel,
    required ValueChanged<T> onSelect,
  }) {
    final paint = AisetPaint.of(context);
    return Padding(
      padding: EdgeInsets.only(top: paint.spacing.micro),
      child: Semantics(
        key: ValueKey<String>('import-flag-$fieldShortName'),
        container: true,
        label: label,
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                key: ValueKey<String>('import-flag-label-$fieldShortName'),
                style: paint.typography.caption
                    .merge(TextStyle(color: paint.secondaryText)),
              ),
            ),
            SizedBox(width: paint.spacing.chipGap),
            Flexible(
              child: Wrap(
                spacing: paint.spacing.chipGap,
                runSpacing: paint.spacing.micro,
                children: [
                  for (final value in values)
                    _FlagChip(
                      keyName:
                          'import-flag-chip-$fieldShortName-${valueLabel(value)}',
                      fieldLabel: label,
                      label: valueLabel(value),
                      active: value == current,
                      onTap: () => onSelect(value),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A tiny panel text line: one painted row under a stable key. Every §D1 line
/// of this panel is one of these, so a test reads the panel's state through
/// keys rather than geometry (S4f: the line names both a text shape and a
/// palette role and never inherits the tree default).
class _ImportLine extends StatelessWidget {
  const _ImportLine({required this.keyName, required this.text, this.color});

  /// The widget-key token of the line.
  final String keyName;

  /// The text to paint: chrome, or chrome plus a stable core code.
  final String text;

  /// An explicit role color; `null` is the secondary line color.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final paint = AisetPaint.of(context);
    return Padding(
      padding: EdgeInsets.symmetric(
          horizontal: paint.spacing.gutter, vertical: paint.spacing.micro),
      child: Text(
        text,
        key: ValueKey<String>(keyName),
        style:
            paint.typography.caption.merge(TextStyle(color: color ?? paint.secondaryText)),
      ),
    );
  }
}

/// One §D1 section header, keyed for the panel tests.
class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.keyName, required this.label});

  /// The widget-key token of the header node.
  final String keyName;

  /// The localized section title.
  final String label;

  @override
  Widget build(BuildContext context) {
    final paint = AisetPaint.of(context);
    return Padding(
      padding: EdgeInsets.only(top: paint.spacing.rowGap),
      child: Semantics(
        key: ValueKey<String>(keyName),
        header: true,
        label: label,
        child: Text(
          label,
          style:
              paint.typography.sectionHeader.merge(TextStyle(color: paint.primaryText)),
        ),
      ),
    );
  }
}

/// One merge-flag value chip: the selected one paints the accent,
/// an inactive one the secondary text color.
class _FlagChip extends StatelessWidget {
  const _FlagChip({
    required this.keyName,
    required this.fieldLabel,
    required this.label,
    required this.active,
    required this.onTap,
  });

  /// The widget-key token: `import-flag-chip-<field>-<value label>`.
  final String keyName;

  /// The flag this chip belongs to, included in the semantics label.
  final String fieldLabel;

  /// The chip's own text.
  final String label;

  /// Whether this chip is the flag's current value.
  final bool active;

  /// Selecting this value.
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final paint = AisetPaint.of(context);
    final Widget tipControl = MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Semantics(
          key: ValueKey<String>(keyName),
          button: true,
          enabled: true,
          selected: active,
          label: '$fieldLabel: $label',
          child: DecoratedBox(
            decoration:
                BoxDecoration(border: Border.all(color: active ? paint.accent : paint.border),
                    borderRadius: BorderRadius.circular(paint.radii.chip)),
            child: Padding(
              padding: EdgeInsets.symmetric(
                  horizontal: paint.spacing.chipGap, vertical: paint.spacing.micro),
              child: Text(
                label,
                style: paint.typography.label.merge(
                    TextStyle(color: active ? paint.accent : paint.secondaryText)),
              ),
            ),
          ),
        ),
      ),
    );
    // §40/LOC-02: this chip is an interactive selector (it
    // stages a merge flag), and its accessible name is the
    // composed '$fieldLabel: $label' below, so the tip uses that same
    // composition rather than a new string.
    return AisetChromeTip.attach(
      context,
      tip: '$fieldLabel: $label',
      debugName: keyName,
      child: tipControl,
    );
  }
}

/// §D1 affordance (a): the merged candidate, shown read-only in exactly the 4d
/// raw-text shape (`_RawTextBody` in `aiset_editor.dart`) — the multiline
/// `EditableText` with `readOnly: true`, which is selectable while typing can
/// change nothing, and paints no caret. Material's `SelectableText` is NOT
/// used (amendment 17), and there is no second nested scrollable: the
/// multiline `EditableText` owns the scroll of its own content (the 4d
/// finding that a second scrollable fights it), inside the same bounded
/// 240 px box the Source panel uses — §D0's no-drift rule.
///
/// The buffer mirrors [text] verbatim, so a re-preview paints the new
/// candidate and never a stale splice.
class _CandidateBody extends StatefulWidget {
  const _CandidateBody({required this.keyName, required this.text});

  /// The widget-key token of the body (`import-candidate-body`).
  final String keyName;

  /// The exact candidate bytes the core answered with.
  final String text;

  /// The maximum painted height; the content scrolls inside it. The 4d
  /// Source panel's own bound, so the two raw views cannot look
  /// different (§D0's no-drift rule).
  static const double maxHeight = 240;

  @override
  State<_CandidateBody> createState() => _CandidateBodyState();
}

class _CandidateBodyState extends State<_CandidateBody> {
  late final TextEditingController _buffer;
  late final FocusNode _focus;

  @override
  void initState() {
    super.initState();
    _buffer = TextEditingController(text: widget.text);
    _focus = FocusNode(debugLabel: 'aiset-${widget.keyName}')..skipTraversal = true;
  }

  @override
  void didUpdateWidget(_CandidateBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) {
      _buffer.value = TextEditingValue(text: widget.text);
    }
  }

  @override
  void dispose() {
    _buffer.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final paint = AisetPaint.of(context);
    return Padding(
      padding: EdgeInsets.symmetric(
          horizontal: paint.spacing.gutter, vertical: paint.spacing.micro),
      child: DecoratedBox(
        decoration: BoxDecoration(border: Border.all(color: paint.border)),
        // The multiline EditableText owns the scroll of its own
        // content inside this fixed box (the 4d `_RawTextBody`
        // shape: a second nested scrollable would fight it).
        child: SizedBox(
          height: _CandidateBody.maxHeight,
          child: Padding(
            padding: EdgeInsets.all(paint.spacing.fieldPadding),
            child: EditableText(
              key: ValueKey<String>(widget.keyName),
              controller: _buffer,
              focusNode: _focus,
              readOnly: true,
              maxLines: null,
              style: paint.typography.caption
                  .merge(TextStyle(color: paint.primaryText)),
              cursorColor: paint.primaryText,
              backgroundCursorColor: paint.border,
            ),
          ),
        ),
      ),
    );
  }
}

/// The panel's widgets-layer button: the same shape as the editor's private
/// `_FlatButton`, restated here because that class is private to the
/// `aiset_editor.dart` library and this file is not part of it. `onTap == null`
/// is the disabled state: greyed, no callback, no throw, and never a simulated
/// action (§D0).
class _ImportButton extends StatelessWidget {
  const _ImportButton({
    required this.label,
    required this.keyName,
    required this.onTap,
    this.hint,
  });

  /// The button's own text.
  final String label;

  /// The widget-key token of the `Semantics` node.
  final String keyName;

  /// The command, or `null` for the disabled state.
  final VoidCallback? onTap;

  /// The amendment-40 hint, published as the semantics label so a
  /// screen reader gets the reason without a tooltip.
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final paint = AisetPaint.of(context);
    final bool enabled = onTap != null;
    final Widget tipControl = MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Semantics(
          key: ValueKey<String>(keyName),
          button: true,
          enabled: enabled,
          label: hint ?? label,
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border.all(color: enabled ? paint.border : paint.disabledText),
              borderRadius: BorderRadius.circular(paint.radii.button),
            ),
            child: Padding(
              padding: EdgeInsets.symmetric(
                  horizontal: paint.spacing.buttonGap,
                  vertical: paint.spacing.fieldVertical),
              child: Text(
                label,
                style: paint.typography.control.merge(TextStyle(
                    color: enabled ? paint.primaryText : paint.disabledText)),
              ),
            ),
          ),
        ),
      ),
    );
    // `SPEC.md` §40/LOC-02, ui-r2c: the help bubble for this
    // control. `AisetChromeTip.attach` is the ONLY thing added and
    // its `tip` is the very expression the `Semantics` node below
    // publishes, so the tooltip text and the accessible name are one
    // resource by construction and cannot drift. The wrapper owns
    // no box and no arena claim, so nothing here moves.
    return AisetChromeTip.attach(
      context,
      tip: hint ?? label,
      debugName: keyName,
      child: tipControl,
    );
  }
}
