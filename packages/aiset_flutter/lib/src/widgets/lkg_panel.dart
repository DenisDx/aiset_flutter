import 'dart:async' show unawaited;

import 'package:aiset_core/aiset_core.dart'
    show
        AisetErrorCode,
        AisetFailure,
        AisetLoadLkgOutcome,
        AisetLoadLkgResult,
        AisetSnapshot;
import 'package:flutter/widgets.dart';

import '../../l10n/app_localizations.dart';
import '../controller/controller.dart';
import 'aiset_host_basics.dart' show chromeOf;
import 'chrome_tooltip.dart' show AisetChromeTip;
import 'import_panel.dart' show AisetImportSourceResult;
import 'theme_resolve.dart' show AisetPaint;

// The Last-known-good panel of the stage-4 document operations
// (`proposal_stage4_service_operations.md` §D4, slice UI-5; `SPEC.md`
// amendments 11 and 14, acceptance LKG-01).
//
// Like `import_panel.dart` and `export_panel.dart` this is a SIBLING file of
// `aiset_editor.dart`, not a `part`: it renders independently of an
// `AisetEditor`, and only `part` files share the library's private namespace,
// so the editor's `_FlatButton` is unreachable here. §D0 mandates the shared
// scaffold, and `ui-r4b` (proposal §9/§10, ruling `UIR4-F1`) puts it on the
// PRESENTATION side rather than in this file: `AisetChrome.presentPanel` supplies
// the title, the bounded scroll and the `panelClose` affordance, and
// this widget returns only the `lkg-panel` body. Because the seam's
// inline path issues the very `AisetEditorPanel(...)` call this `build` used to
// make, a bare host's rendering is unchanged (§2 path 3's
// byte-identity, now true by construction).
//
// The §D4 rules this file implements:
//
//  * **A live query, never a cached banner.** Opening the panel IS the
//    command: `initState` issues
//    `AisetService.loadLkg(documentId, principal: principal)`
//    and nothing else. §D4 makes the command always available and run on
//    demand, so there is no host seam here and no cached result the
//    editor could hand in.
//  * **READ-ONLY, absolutely.** This file calls `loadLkg` and NOTHING
//    else on the service — no `applyOperations`, no
//    `importDocument`, no commit surface, no `controller.reload()`. LKG-01's
//    "a fallback is reported and MUST NOT overwrite the current source" is what
//    the core guarantees and this panel does not even try to break it:
//    there is deliberately NO "Restore from LKG" button, because rollback is
//    the unlanded 4e-core-rollback slice (its third `_commit` call
//    site needs explicit approval) and a button that called nothing
//    would be the fake affordance §D0 forbids.
//  * **The five honest outcomes stay distinct** (amendment 11): `recovered`,
//    `absent`, `unavailable`, `allBackupsInvalid`, `storageError` each render
//    their own ARB line, and `absent` (no slots) is never shown
//    as `allBackupsInvalid` (slots exist, none validates). A missing
//    capability is shown as missing (`unavailable`), never as an empty success
//    (SPEC 11 capability honesty, and the core's own answer for an
//    adapter that declares no `load_lkg`).
//  * **Nothing that reads like a restore in a non-recovered outcome.**
//    `allBackupsInvalid` shows the code and NOTHING else: the invalid
//    bytes failed against the current descriptor, so offering them for a view
//    or an import would be the exact LKG-01 violation the core forbids.
//    `storageError` shows the code plus the one thing §D4 allows — Retry,
//    which re-issues the same read-only query.
//  * **The ONE acted affordance** is "Use the recovered copy as Import
//    source" (`lkgUseAsImport`), and it acts by handing the text to the
//    owner through [AisetLkgImportHandoff]. The copy then goes through the
//    whole §D1 merged-import review — the same flags, diff, confirmation
//    and CAS commit as any other import — so LKG cannot bypass
//    amendment 12's confirmation ladder by being dressed as a button.
//  * **SEC-01 posture, no second redaction.** The recovered snapshot is
//    already the CALLER principal's authorized projection (`loadLkg` filters
//    through the one `_authorized` gate, finding R2-03's rule), so the panel
//    re-redacts nothing. It reads the text ONLY behind
//    `rawSourceVisible`: that getter THROWS `SECRET_ACCESS_DENIED` on a
//    withheld copy, so the guard is a plain condition, never a
//    `try`/`catch`, and a withheld copy renders the summary WITHOUT the
//    text affordances (the §D5 "not available" posture).
//  * **Thrown caller errors are rendered, never allowed to escape** (§D0):
//    `loadLkg` THROWS `NOT_FOUND` for an unregistered id and `FORBIDDEN`
//    for a principal without `settings_load_lkg` BEFORE any outcome exists.
//    The panel catches and paints the Doctor precedent line
//    `statusRefused (CODE)` — no new ARB key, because the stable code is
//    core data on amendment 26's code-keyed channel.
//  * **Values-free reporting** (§D0): pointers, codes and the
//    adapter's revision HASH are shown; no configured value and no
//    source body is painted. The `detail` strings of the
//    `absent`/`unavailable` answers are the adapter's own pointer-only
//    diagnostics and render verbatim beside the outcome line — they are
//    core data, not chrome, so they get no ARB key.
//  * **Close drops the buffers** (§D0). The result and its authorized text
//    live only in this widget's `State`, so the owner removing the widget on
//    close guarantees no recovered copy outlives the panel. Every
//    write-back is behind the panel-local [_generation] epoch: a reply that
//    raced a close, a re-open or a Retry can never paint over a
//    newer fetch.

/// The handed-off source copy [LkgPanel]'s "Use the recovered copy as Import
/// source" command gives its owner (§D4).
///
/// The value is the recovered snapshot's AUTHORIZED text plus the label
/// `last-known-good <lkgRevision-short>`; the owner feeds it to the §D1
/// merged-import review as the source. It is a hand-off, not a
/// write: nothing is committed here.
typedef AisetLkgImportHandoff = void Function(AisetImportSourceResult source);

/// The bounded tail of an adapter revision token used in the Import label
/// (§D4's "last-known-good `lkgRevision-short`").
///
/// The part after the first `:` is what tells two copies apart — the hash
/// algorithm prefix does not — and only the LAST [maxLength] characters of that
/// part are kept, so a long digest still fits a label. A token with
/// no `:` is bounded the same way; an empty token stays empty.
String lkgShortRevision(String revision, {int maxLength = 8}) {
  final colon = revision.indexOf(':');
  final tail =
      colon >= 0 && colon + 1 < revision.length ? revision.substring(colon + 1) : revision;
  if (tail.length <= maxLength) return tail;
  return tail.substring(tail.length - maxLength);
}

/// The inline Last-known-good panel of §D4: the five honest outcomes,
/// the header repeat of the "currently on a recovered copy" evidence, the
/// `storageError` Retry, and the one acted affordance that feeds a recovered
/// copy to the Import review.
///
/// The panel reads [AisetEditorController.service],
/// [AisetEditorController.documentId] and
/// [AisetEditorController.principal] verbatim and re-derives no authorization
/// (HUI-09): the service checks the `settings_load_lkg` gate again on every
/// call, and the whole command writes nothing.
///
/// **State ownership** (§D0): the result and its authorized text live only
/// in this widget's `State`; the owner removes the widget on close, so no
/// recovered copy outlives the panel, and the next command re-queries the
/// chain.
///
/// ## Stable keys (for the panel tests and the host)
///
///  * `lkg-panel` — the body root.
///  * `lkg-loading` — the busy line while the read-only query is in
///    flight.
///  * `lkg-on-recovered-copy` — the §D4 header repeat, present in a
///    settled view while the CURRENT session's snapshot reports
///    `loadedFrom: lkg`.
///  * `lkg-recovered`, `lkg-recovered-note`, `lkg-absent`,
///    `lkg-unavailable`, `lkg-all-invalid`, `lkg-storage-error` — the five
///    outcome lines; the last two carry the stable code, the middle two the
///    adapter's `detail` diagnostic.
///  * `lkg-revision` — the `lkgRevision` token row (a hash, verbatim).
///  * `lkg-use-as-import` — the one acted affordance; ONLY with a recovered
///    copy whose source text this principal may read.
///  * `lkg-retry` — §D4's single `storageError` action (re-issue the read).
///  * `lkg-untouched` — the honest "nothing was changed" line of every
///    settled outcome, recovered included.
///  * `lkg-refused` — the §D0 rendering of a THROWN caller error
///    (`NOT_FOUND` / `FORBIDDEN`) as `statusRefused (CODE)`.
///  * `panel-close` — the close affordance of the shared scaffold
///    (`AisetChrome.presentPanel` supplies it: on the inline path
///    it is `AisetEditorPanel`'s, on a floating path the surface's
///    `chrome-close:<keyName>`).
class LkgPanel extends StatefulWidget {
  /// Builds the Last-known-good panel BODY over [controller]'s document and
  /// actor, handing a recovered copy to [onUseAsImport].
  ///
  /// `ui-r4b` (ruling `UIR4-F1`): the scaffold is NOT this widget's
  /// job any more — `AisetChrome.presentPanel` supplies the title and the
  /// `panelClose` affordance, and its inline path is the same
  /// `AisetEditorPanel(...)` call this `build` used to make.
  const LkgPanel({
    super.key,
    required this.controller,
    this.onUseAsImport,
  });

  /// The editor whose document is consulted; its service, document id and
  /// actor are used as-is.
  final AisetEditorController controller;

  /// The §D4 import hand-off. `null` — or a recovered copy this principal may
  /// not read — renders no `lkgUseAsImport` button at all: §D0's
  /// rule that an action the owner cannot take is never simulated.
  final AisetLkgImportHandoff? onUseAsImport;

  @override
  State<LkgPanel> createState() => _LkgPanelState();
}

/// The §D4 fetch ladder: `loading → done(result) / refused(thrown failure)`.
enum _LkgPhase {
  /// The read-only `loadLkg` query is in flight.
  loading,

  /// The query answered one of the five outcome classes as a VALUE.
  done,

  /// The query THREW a caller error (§D0 renders it by code).
  refused,
}

class _LkgPanelState extends State<LkgPanel> {
  /// The panel-local fetch epoch (§D0's generation guard): bumped on dispose
  /// and on Retry, so a reply from a superseded fetch can never paint over
  /// a newer one or write into a State that is going away.
  int _generation = 0;

  /// The current phase. `initState` does not assign it: the panel
  /// mounts ONLY when it is open, so the FIRST state IS the fetch and
  /// the field initializer already says `loading`.
  _LkgPhase _phase = _LkgPhase.loading;

  /// The settled outcome value, or `null` before it arrives. The
  /// recovered snapshot's AUTHORIZED text is held nowhere else, and only
  /// for as long as this widget is mounted (§D0's buffer rule).
  AisetLoadLkgResult? _result;

  /// The caller error the query threw, or `null`. A refusal never throws
  /// into the widget tree (§D0).
  AisetFailure? _failure;

  @override
  void initState() {
    super.initState();
    // §D4: opening IS the command. The read is not awaited: the reply may land
    // after the panel is gone, and the generation guard makes that harmless.
    unawaited(_fetch(_generation));
  }

  @override
  void dispose() {
    _generation++;
    super.dispose();
  }

  AisetEditorController get _editor => widget.controller;

  /// Writes [update] only while this State is still mounted and [generation] is
  /// current (§D0: a reply that raced a close or a newer fetch is
  /// dropped, and no `setState` is scheduled into a dead State).
  void _apply(int generation, void Function() update) {
    if (!mounted || generation != _generation) return;
    setState(update);
  }

  /// §D4's live query, run THROUGH THE SERVICE (HUI-09: this widget calls and
  /// renders the answer; it checks no permission and grants nothing).
  ///
  /// `loadLkg` answers its five outcomes as VALUES and THROWS its
  /// caller errors (`NOT_FOUND`, `FORBIDDEN`) before any result exists, so
  /// both shapes are handled here: a value goes to `done`, a
  /// thrown failure to `refused`. Nothing escapes into the tree.
  Future<void> _fetch(int generation) async {
    final AisetLoadLkgResult result;
    try {
      result = await _editor.service.loadLkg(
        _editor.documentId,
        principal: _editor.principal,
      );
    } on AisetFailure catch (failure) {
      _apply(generation, () {
        _result = null;
        _failure = failure;
        _phase = _LkgPhase.refused;
      });
      return;
    } on Object catch (error) {
      // The surface failed outside its contract. There is no code of the
      // panel's own to invent, so the stable `STORAGE_ERROR` names it
      // and the exception TYPE is the diagnostic — never a message,
      // which could carry a value (the import panel's reader does the same).
      _apply(generation, () {
        _result = null;
        _failure = AisetFailure(
          AisetErrorCode.storageError,
          'The last-known-good query failed outside its contract',
          detail: error.runtimeType.toString(),
        );
        _phase = _LkgPhase.refused;
      });
      return;
    }
    _apply(generation, () {
      _result = result;
      _failure = null;
      _phase = _LkgPhase.done;
    });
  }

  /// §D4's single `storageError` action: re-issue the read-only query. Bumping
  /// the epoch first is what makes a reply to the failed fetch (or a second
  /// tap) unable to paint — the guard is the whole point of routing the
  /// retry through a new generation.
  void _retry() {
    if (_phase == _LkgPhase.loading) return; // §D0 re-entry guard.
    final generation = ++_generation;
    setState(() {
      _phase = _LkgPhase.loading;
      _result = null;
      _failure = null;
    });
    unawaited(_fetch(generation));
  }

  /// The recovered copy's text for THIS principal, or `null` when the
  /// authorization projection withholds it.
  ///
  /// The guard is exactly `rawSourceVisible` and NOT a `try`:
  /// `AisetSnapshot.sourceText` THROWS `SECRET_ACCESS_DENIED` on a withheld
  /// copy, and a panel that caught its own permission error
  /// would be re-deriving authorization (forbidden, HUI-09).
  String? _authorizedSourceText(AisetSnapshot? snapshot) {
    if (snapshot == null) return null;
    return snapshot.rawSourceVisible ? snapshot.sourceText : null;
  }

  /// §D4's only acted affordance: hand the recovered text to the owner's
  /// §D1 review. The panel writes nothing itself and keeps no
  /// copy of its own beyond the [_result] it already holds.
  ///
  /// The label names the source honestly as a last-known-good copy and
  /// bounds the revision token with [lkgShortRevision]. It is built from
  /// the two tokens §D4 fixes ("last-known-good" plus the
  /// `lkgRevision-short` token) — the core's own revision hash plus a fixed
  /// provenance word — and not a user-facing sentence, so it is
  /// deliberately not an ARB resource: the review's source row renders
  /// whatever label the source carries, and no translation of a hash is
  /// meaningful.
  void _useAsImport() {
    final AisetLoadLkgResult? result = _result;
    final AisetSnapshot? snapshot = result?.snapshot;
    final String? text = _authorizedSourceText(snapshot);
    if (result == null || text == null) return; // Never offered; never faked.
    widget.onUseAsImport?.call(AisetImportSourceResult(
      text: text,
      displayName: 'last-known-good ${lkgShortRevision(result.lkgRevision ?? '')}',
    ));
  }

  @override
  Widget build(BuildContext context) {
    final chrome = chromeOf(context);
    // ui-r4b (`UIR4-F1`): the BODY only — the scaffold belongs to
    // whoever presents this through `AisetChrome.presentPanel`.
    return Column(
      key: const ValueKey<String>('lkg-panel'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: _bodyRows(chrome),
    );
  }

  /// The panel body for the current phase.
  List<Widget> _bodyRows(AppLocalizations chrome) {
    switch (_phase) {
      case _LkgPhase.loading:
        return [_LkgLine(keyName: 'lkg-loading', text: chrome.lkgLoading)];
      case _LkgPhase.refused:
        final AisetFailure? failure = _failure;
        if (failure == null) return const <Widget>[];
        // The §D0 rendering of a thrown caller error, verbatim the Doctor
        // panel's precedent: the ARB "Refused" word plus the stable code, so
        // no new key is invented for core data.
        return [
          _LkgLine(
            keyName: 'lkg-refused',
            text: '${chrome.statusRefused} (${failure.code})',
            color: AisetPaint.of(context).error,
          ),
        ];
      case _LkgPhase.done:
        return _outcomeRows(chrome, _result!);
    }
  }

  /// The settled view of one of the five outcomes. The order is
  /// §D4's: the header repeat, the outcome line and what belongs to it, then
  /// the honest "nothing was changed" line.
  List<Widget> _outcomeRows(AppLocalizations chrome, AisetLoadLkgResult result) {
    final rows = <Widget>[
      // §D4's header rule: when the session ITSELF started from the bootstrap
      // fallback, the banner's `loadedFrom: lkg` evidence is repeated here so
      // "you are currently on a recovered copy" is never only-in-a-log. The
      // editor's own snapshot is the source of that fact; the panel
      // re-derives nothing.
      if (_editor.snapshot?.loadedFrom == 'lkg')
        _LkgLine(keyName: 'lkg-on-recovered-copy', text: chrome.lkgOnRecoveredCopy),
    ];
    switch (result.outcome) {
      case AisetLoadLkgOutcome.recovered:
        rows.add(_LkgLine(
          keyName: 'lkg-recovered',
          text: _withDetail(chrome.lkgOutcomeRecovered, result),
        ));
        // The honest framing §D4 asks for: what the chain holds NOW,
        // validated against this document's CURRENT descriptor at read
        // time.
        rows.add(
            _LkgLine(keyName: 'lkg-recovered-note', text: chrome.lkgRecoveredNote));
        // The adapter's revision token — a hash, values-free by
        // construction — shown verbatim.
        rows.add(_LkgLine(
          keyName: 'lkg-revision',
          text: '${chrome.lkgRevisionLabel}: ${result.lkgRevision ?? ''}',
        ));
        // The ONE acted affordance, and only for a copy whose text this
        // principal may actually read AND an owner that can take the
        // hand-off. With the source withheld the summary stands alone
        // (the §D5 "not available" posture) — no placeholder, no partial
        // text, no affordance that cannot work.
        if (widget.onUseAsImport != null &&
            _authorizedSourceText(result.snapshot) != null) {
          rows.add(_Command(
            label: chrome.lkgUseAsImport,
            keyName: 'lkg-use-as-import',
            onTap: _useAsImport,
          ));
        }
      case AisetLoadLkgOutcome.absent:
        rows.add(_LkgLine(
          keyName: 'lkg-absent',
          text: _withDetail(chrome.lkgOutcomeAbsent, result),
        ));
      case AisetLoadLkgOutcome.unavailable:
        rows.add(_LkgLine(
          keyName: 'lkg-unavailable',
          text: _withDetail(chrome.lkgOutcomeUnavailable, result),
        ));
      case AisetLoadLkgOutcome.allBackupsInvalid:
        // §D4: the code and nothing else. The invalid bytes are NEVER offered
        // for viewing or importing — presenting them would invite the exact
        // LKG-01 violation the core forbids.
        rows.add(_LkgLine(
          keyName: 'lkg-all-invalid',
          text: _withCode(chrome.lkgOutcomeAllInvalid, result),
        ));
      case AisetLoadLkgOutcome.storageError:
        rows.add(_LkgLine(
          keyName: 'lkg-storage-error',
          text: _withCode(chrome.lkgOutcomeStorageError, result),
        ));
        // §D4: Retry (re-issue the read) is the only thing this outcome
        // offers, and there is nothing else to offer.
        rows.add(_Command(
          label: chrome.lkgRetry,
          keyName: 'lkg-retry',
          onTap: _retry,
        ));
    }
    // Every settled outcome leaves the current document exactly as it was —
    // including a recovered read, because this panel writes nothing at all.
    rows
        .add(_LkgLine(keyName: 'lkg-untouched', text: chrome.lkgCurrentUntouched));
    return rows;
  }

  /// The outcome line with the adapter's pointer-only diagnostic appended
  /// verbatim when the core carried one (§D4: `detail` is adapter diagnostics,
  /// not chrome, so it gets no ARB key of its own).
  String _withDetail(String line, AisetLoadLkgResult result) {
    final detail = result.detail;
    return detail.isEmpty ? line : '$line — $detail';
  }

  /// The same line with the carried failure's stable code (§D4:
  /// `allBackupsInvalid` and `storageError` are reported BY CODE, which is
  /// amendment 26's code-keyed channel and therefore also not an ARB resource).
  String _withCode(String line, AisetLoadLkgResult result) {
    final AisetFailure? failure = result.failure;
    return failure == null ? line : '$line (${failure.code})';
  }
}

/// A tiny panel text line: one painted row under a stable key. Every §D4 line
/// of this panel is one of these, so a test reads the panel's state through
/// keys rather than geometry (S4f: the line names both a text shape and a
/// palette role and never inherits the tree default).
class _LkgLine extends StatelessWidget {
  const _LkgLine({required this.keyName, required this.text, this.color});

  /// The widget-key token of the line.
  final String keyName;

  /// The text to paint: chrome, or chrome plus a stable core code or an
  /// adapter diagnostic.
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
        style: paint.typography.caption
            .merge(TextStyle(color: color ?? paint.secondaryText)),
      ),
    );
  }
}

/// One command of the panel, laid out the way the Import panel lays
/// out its own commands.
class _Command extends StatelessWidget {
  const _Command({
    required this.label,
    required this.keyName,
    required this.onTap,
  });

  /// The button's own text.
  final String label;

  /// The widget-key token of the `Semantics` node.
  final String keyName;

  /// The command.
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(top: AisetPaint.of(context).spacing.rowGap),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: _LkgButton(
          label: label,
          keyName: keyName,
          onTap: onTap,
        ),
      ),
    );
  }
}

/// The panel's widgets-layer button: the same shape as the editor's private
/// `_FlatButton`, restated here (as `export_panel.dart`'s `_ExportButton` and
/// `import_panel.dart`'s `_ImportButton` do) because that class is private to
/// the `aiset_editor.dart` library and this file is not part of it.
/// `onTap == null` is the disabled state: greyed, no callback, no
/// throw, and never a simulated action (§D0).
class _LkgButton extends StatelessWidget {
  const _LkgButton({
    required this.label,
    required this.keyName,
    required this.onTap,
  });

  /// The button's own text.
  final String label;

  /// The widget-key token of the `Semantics` node.
  final String keyName;

  /// The command, or `null` for the disabled state.
  final VoidCallback? onTap;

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
          // The command's own text is its accessible name; these
          // two commands carry no separate hint resource (§D4 adds none).
          label: label,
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
    // (§D4 gives these two commands no separate `hint*`
    // resource, and this round adds none: the ARB stays at 241.
    // `label` IS the semantics label the node publishes a few lines
    // below, so the identity rule still holds — see the class doc.)
    return AisetChromeTip.attach(
      context,
      tip: label,
      debugName: keyName,
      child: tipControl,
    );
  }
}
