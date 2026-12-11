import 'package:aiset_core/aiset_core.dart' show AisetExportResult, AisetPermission;
import 'package:flutter/widgets.dart';

import '../../l10n/app_localizations.dart';
import '../controller/controller.dart';
import 'aiset_host_basics.dart' show chromeOf;
import 'chrome_tooltip.dart' show AisetChromeTip;
import 'theme_resolve.dart' show AisetPaint;

// The Export panel of the stage-4 document operations
// (`proposal_stage4_service_operations.md` §D2, slice UI-3; `SPEC.md`
// amendment 12 with `SPEC_.md` amendment 45) and its host seam.
//
// It is a sibling file of `aiset_editor.dart`, NOT a `part`: it
// renders independently of an `AisetEditor`, and only
// `part` files share the library's private namespace, so the editor's
// private `_FlatButton`/`_ChipBox` are unreachable
// here. §D0 mandates the shared scaffold — UI-1 ships it
// precisely so the four operation panels cannot drift apart the way the
// two capability copies did (§D6 ESCALATE-1) — and `ui-r4b`
// (`proposal_ui_update1.md` §9/§10, ruling `UIR4-F1`) puts it on the
// PRESENTATION side: `AisetChrome.presentPanel` supplies the title, the
// `panelClose` affordance, the bounded self-scrolling viewport and the theme
// paint, and this widget returns only the §D2 body rows. The seam's INLINE path
// issues the very `AisetEditorPanel(...)` call this `build` used to
// make, with the same arguments, so a bare host's pixels do not move.
//
// The §D2 rules this file implements, in the order they appear:
//
//  * **The SAVED version only.** The export always runs
//    `AisetService.exportDocument` over the stored document. The one thing
//    UI-3 MUST NOT do is export `controller.lastValidation.candidateText` —
//    that text is the SEC-01 write projection, it is NOT
//    secret-omission-spliced, and shipping it under the export label would
//    silently break the amendment-45 posture. With a pending draft the panel
//    shows the fixed `exportSavedVersionNote` instead: the copy is the saved
//    version, the unsaved draft is not in it.
//  * **The library owns no I/O.** The bytes leave only through the
//    host-injected [AisetExportSink]; the panel never opens a file, a share
//    sheet or a browser download, and stores no host path (the
//    repository path-hygiene rule).
//  * **The confirmation ladder** (§D2 items 1-3): `exportSecrets` is OFF by
//    default and the OFF path needs only `settings_read_source`; turning it
//    ON is a two-permission act (`settings_export_secret` AND
//    `settings_read_secret`) and with either absent the control renders
//    disabled with the hint naming what is missing; the ON direction
//    additionally requires the separate `exportSecretConfirmCheck` tick
//    before the Export command enables.
//  * **Amendment-45 labeling.** The result line and the sink request carry
//    the copy's true nature, derived from the CORE's
//    `AisetExportResult.secretStripped` flag and from the direction the
//    command actually ran with — never from a post-hoc guess.
//  * **Refusals are values, never throws** (§4b). `exportDocument` answers
//    `NOT_FOUND` / `FORBIDDEN` / `SECRET_ACCESS_DENIED` / `PARSE_ERROR` /
//    `BAD_REQUEST` / `COMMENT_PRESERVATION_CONFLICT` in
//    `AisetExportResult.failure`; the panel paints `exportRefused` with the
//    stable code and hands the sink nothing.
//  * **Advisory enablement is chrome only** (§D0). The Export button
//    pre-disables for a principal without `settings_read_source`; the
//    service is the real gate and would refuse anyway (HUI-09),
//    the UI simply does not offer the command.
//  * **Close drops the buffers** (§D0's generalized 4d generation guard). The
//    exported text and every outcome live only in this widget's `State`, so
//    `onClose` tearing the subtree down guarantees that no document-derived
//    copy outlives the panel.
//
// **IO-01**: the panel's only service call is
// [AisetService.exportDocument], a read that touches no write gate. It never
// calls `applyOperations`, `importDocument`, `doctor(fix:)` or any other
// commit path, so a successful export changes neither the revision nor the
// active settings.

/// Where an export copy is written
/// (`proposal_stage4_service_operations.md` §D2, slice UI-3).
///
/// Symmetric to the Import reader: the library stays platform-neutral and
/// never opens a file or a browser download itself. The host performs the
/// platform action (a native save dialog or share sheet; a Web browser
/// download — `SPEC.md` amendment 12 names each mode's mechanism) and answers
/// with a typed [AisetSinkOutcome].
///
/// Returning `null` is the USER CANCEL (`SPEC.md` IO-06): nothing changes, no
/// status line is painted, no state is touched, and no error is reported. A
/// sink that hangs is the host's contract violation: the panel blocks
/// re-entry while a sink is in flight and offers no cancel of its own, because
/// the core call has already returned the text and there is nothing left in
/// the pipeline to cancel.
typedef AisetExportSink = Future<AisetSinkOutcome?> Function(
    AisetExportRequest request);

/// The copy the [AisetExportSink] hands to the host (§D2:
/// `{ text, suggestedName, secretStripped, verbatimWithSecrets }`). The two
/// flags carry the amendment-45 label with the bytes, so the host names the
/// copy it writes honestly instead of re-deriving its nature from the last
/// toggle state it saw.
@immutable
class AisetExportRequest {
  /// Describes one copy to write.
  const AisetExportRequest({
    required this.text,
    required this.suggestedName,
    required this.secretStripped,
    required this.verbatimWithSecrets,
  });

  /// The exported source bytes: the secret-omitted CST-deletion splice, or
  /// the verbatim stored source when [verbatimWithSecrets] is set.
  final String text;

  /// The display-only name suggestion `<documentId>.json5` (§D2). It is a
  /// LABEL: the host may use or ignore it, and the library neither
  /// stores nor resolves a filesystem path.
  final String? suggestedName;

  /// The CORE's flag: at least one `secret` node and its whole subtree were
  /// omitted from the copy (`AisetExportResult.secretStripped`).
  final bool secretStripped;

  /// The export ran in the `exportSecrets = ON` direction, so the text is the
  /// verbatim stored bytes with the secret values included.
  final bool verbatimWithSecrets;
}

/// The host's typed answer to one [AisetExportRequest] (§D2). The panel
/// renders the failure by its stable code and never echoes the bytes or a
/// path.
@immutable
class AisetSinkOutcome {
  /// Records whether the host wrote the copy.
  const AisetSinkOutcome({required this.success, this.failureCode});

  /// True when the host wrote the file/download.
  final bool success;

  /// The stable code of a failed write, e.g. `'STORAGE_ERROR'` or a quota
  /// code. It is the HOST's code, not a core `AisetErrorCode`, so the
  /// panel paints it verbatim next to `exportRefused` — which lets a user
  /// tell a host-side write failure apart from a core refusal. `null` when
  /// [success].
  final String? failureCode;
}

/// The inline Export panel of §D2: the saved-version draft note, the
/// secrets toggle with its permission gate and its mandatory ON confirm,
/// the array-secret caveat, the Export command and the outcome ladder.
///
/// The panel reads [AisetEditorController.service],
/// [AisetEditorController.documentId] and
/// [AisetEditorController.principal] verbatim and re-derives no
/// authorization (HUI-09: the service checks every call
/// again).
///
/// **State ownership** (§D0): the exported text and every outcome live only in
/// this widget's `State`. The owner removes the widget on close, so no
/// document-derived copy outlives the panel; the next command re-reads the
/// stored bytes.
///
/// The draft note reflects `controller.stagedOperations` AT BUILD
/// TIME: the panel is a pure listener of the controller's public
/// state, so its owner rebuilds it when the draft changes (the same
/// posture as every other editor widget under `AisetEditor`, which owns
/// the controller subscription).
class ExportPanel extends StatefulWidget {
  /// Builds the Export panel BODY over [controller]'s document and actor,
  /// writing through the host's [sink].
  ///
  /// `ui-r4b` (proposal §9/§10, ruling `UIR4-F1` — "the seam owns the
  /// scaffold; the panels become BODIES"): this widget no longer renders
  /// `AisetEditorPanel`. The title, the hint, the bounded scroll and the
  /// `panelClose` affordance are supplied by whoever PRESENTS the body —
  /// `AisetChrome.presentPanel(...)`, whose inline path is literally
  /// `AisetEditorPanel(titleText, hintText, body, onClose)`, i.e. the same
  /// scaffold with the same parameters, so a bare host's pixels do
  /// not move (§2 path 3's byte-identity, now true BY CONSTRUCTION: there is
  /// exactly one `AisetEditorPanel` call per panel, in the seam).
  const ExportPanel({
    super.key,
    required this.controller,
    required this.sink,
  });

  /// The editor whose document is exported; its service, document id and
  /// actor are used as-is.
  final AisetEditorController controller;

  /// The host's destination seam. The panel never writes anywhere else, and
  /// with no sink wired the owner keeps the toolbar command disabled (§D0:
  /// no seam, no fake).
  final AisetExportSink sink;

  @override
  State<ExportPanel> createState() => _ExportPanelState();
}

class _ExportPanelState extends State<ExportPanel> {
  // -- panel-local state (the §D2 flow) ------------------------------------

  /// An export is in flight — the core call or the sink. Every control in the
  /// panel is inert while this is set, which is the §D0 re-entry guard: a
  /// double tap cannot fire two reads.
  bool _exporting = false;

  /// The core's completed `exportDocument` answer, or `null` before the first
  /// command. This is the ONLY place the exported text is held, and it is
  /// held only for as long as the panel is mounted (§D0's buffer rule).
  AisetExportResult? _outcome;

  /// The host's FAILURE answer to the last request, or `null`. Set only
  /// when the sink replied and the reply said the write
  /// failed; a cancel and a success both leave it `null`, which is why
  /// [_sinkCancelled] below is what tells those two apart.
  ///
  /// By the time the outcome ladder can paint (the busy flag is down) the
  /// sink has ALWAYS replied: the flow leaves [_exporting] only after the
  /// await, and a core refusal never reaches the seam at all.
  AisetSinkOutcome? _sinkFailed;

  /// The sink's reply was `null`, i.e. the user cancelled the host's
  /// save dialog (§D2 / IO-06). Tracked separately from a success because
  /// the two paint differently: a cancel paints NOTHING (no copy was
  /// written, so an `exportDone` line would claim a write), a success
  /// paints the done line and the amendment-45 label.
  bool _sinkCancelled = false;

  /// The `exportSecrets` toggle. OFF is the default (§D2 item 1: the safe
  /// direction needs only `settings_read_source` and the core performs the
  /// omission pass).
  bool _exportSecretsOn = false;

  /// The §D2 item-3 confirm of the ON direction: a separate, mandatory tick
  /// whose text states the risk in plain terms.
  bool _secretConfirmChecked = false;

  /// The direction the in-flight/last settled command went out with, captured
  /// when the command started. The controls are inert while
  /// [_exporting], so today the live toggle cannot move underneath a
  /// running command; capturing the value anyway means the outcome
  /// label and the request provably describe the SAME copy even if a later
  /// slice unlocks the controls mid-flight.
  bool _commandExportSecrets = false;

  // -- the §4b / §D2 advisory gates ----------------------------------------

  /// The §4b gate of the safe direction. Advisory only: `exportDocument`
  /// answers a missing permission as a `FORBIDDEN` VALUE, so the panel
  /// COULD surface the refusal; §D0 makes the enablement chrome, so
  /// the command simply does not offer it.
  bool get _canReadSource =>
      widget.controller.principal.has(AisetPermission.readSource);

  /// §D2 item 2: turning `exportSecrets` ON needs `settings_export_secret`
  /// AND `settings_read_secret`. With either absent the toggle is disabled
  /// and the hint names exactly what is missing (§D0).
  bool get _canToggleSecrets =>
      widget.controller.principal.has(AisetPermission.exportSecret) &&
      widget.controller.principal.has(AisetPermission.readSecret);

  /// The Export command is enabled when nothing is in flight, the actor
  /// may read the source, and — for the ON direction — the separate confirm
  /// has been ticked.
  bool get _exportEnabled =>
      !_exporting &&
      _canReadSource &&
      !(_exportSecretsOn && !_secretConfirmChecked);

  /// Runs the export: the core read, then the host sink, then the outcome
  /// (§D2). Every refusal is a VALUE on this path (`exportDocument` never
  /// throws a caller error, and the sink answers typed outcomes), so
  /// no `try` is needed — the panel cannot let an error escape
  /// because none occurs.
  Future<void> _onExport() async {
    if (_exporting) return; // §D0 re-entry guard (belt and braces).
    final bool exportSecrets = _exportSecretsOn;
    setState(() {
      _exporting = true;
      _commandExportSecrets = exportSecrets;
      _sinkFailed = null; // A fresh run replaces the previous answer.
      _sinkCancelled = false;
    });

    // The SAVED version, always — never `lastValidation.candidateText`.
    final AisetExportResult result = await widget.controller.service.exportDocument(
      widget.controller.documentId,
      principal: widget.controller.principal,
      exportSecrets: exportSecrets,
    );
    // §D0's close rule: the owner may have torn the panel down while
    // the read was in flight, and its buffers must not be repopulated
    // after it is gone (the same `!mounted` guard the 4d Source
    // fetch and the Doctor diagnosis use).
    if (!mounted) return;
    setState(() => _outcome = result);

    final String? text = result.sourceText;
    if (result.failure != null || text == null) {
      // Nothing was exported; the refusal line paints and the sink is
      // NEVER invoked on this path.
      setState(() => _exporting = false);
      return;
    }

    final AisetSinkOutcome? outcome = await widget.sink(
      AisetExportRequest(
        text: text,
        // A display-only suggestion built from the document id — never a
        // path the library stores or resolves.
        suggestedName: '${widget.controller.documentId}.json5',
        secretStripped: result.secretStripped,
        verbatimWithSecrets: exportSecrets,
      ),
    );
    if (!mounted) return; // The panel closed while the host dialog was up.

    // A `null` reply is the user cancelling the host's save dialog (IO-06):
    // not an error, no status line, no state change. It is recorded in
    // [_sinkCancelled] so the ladder can tell a cancel apart from a
    // write that succeeded — both leave `_sinkFailed` null.
    setState(() {
      if (outcome == null) {
        _sinkCancelled = true; // IO-06: cancel, not an error.
      } else if (!outcome.success) {
        _sinkFailed = outcome;
      }
      _exporting = false;
    });
  }

  /// The amendment-45 label of a copy, derived from the CORE's flag and
  /// the direction the command actually ran with — never guessed:
  ///
  ///  * `secretStripped` ⇒ a **secret-stripped copy**
  ///    (`exportSecretStrippedLabel`);
  ///  * the ON direction with nothing stripped ⇒ the copy **contains the
  ///    secret values** (`exportWithSecretsLabel`; the core guarantees
  ///    `secretStripped == false` on the verbatim form, so the two
  ///    branches cannot both fire);
  ///  * an OFF run over a document with no reachable secret ⇒ no label,
  ///    because neither statement is true of that copy.
  String? _labelFor(AppLocalizations chrome, AisetExportResult result) {
    if (result.secretStripped) return chrome.exportSecretStrippedLabel;
    if (_commandExportSecrets) return chrome.exportWithSecretsLabel;
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final chrome = chromeOf(context);
    final paint = AisetPaint.of(context);
    final AisetExportResult? outcome = _outcome;
    // The ladder paints once the command has fully settled; while it runs the
    // busy line is the panel's whole answer (§D2 "Progress/busy").
    final bool settled = !_exporting;
    // A core refusal, or the defensive guard the §D2 contract asks for:
    // a settled answer with no failure and no text exported
    // NOTHING, which is reported the same honest way (with no invented code).
    final bool refused = outcome != null &&
        (outcome.failure != null || outcome.sourceText == null);
    return Column(
      key: const ValueKey<String>('export-panel'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. The saved-version note, only with a pending draft (§D2: export
        //    never writes the draft, and the user must be told so rather
        //    than left to infer it).
        if (widget.controller.stagedOperations.isNotEmpty)
          _ExportNote(
            text: chrome.exportSavedVersionNote,
            keyName: 'export-saved-version-note',
          ),
        // 2. The secrets toggle, its permission hint, its ON confirm.
        _ExportCheckRow(
          keyName: 'export-secrets-toggle',
          label: chrome.exportSecretsLabel,
          labelKey: 'export-secrets-label',
          on: _exportSecretsOn,
          enabled: _canToggleSecrets && !_exporting,
          onChanged: (_) => setState(() {
            _exportSecretsOn = !_exportSecretsOn;
            // The confirm belongs to the ON direction only: turning the
            // direction back OFF drops the spent tick, so the
            // next ON needs a fresh one (§D2 item 3).
            if (!_exportSecretsOn) _secretConfirmChecked = false;
          }),
        ),
        // A disabled control explains itself (amendment 40): a plain visible
        // line naming the missing permissions — NOT a
        // tooltip, which needs an Overlay (§D0's dialog-free rule).
        if (!_canToggleSecrets)
          _ExportNote(
            text: chrome.exportSecretsDisabledHint,
            keyName: 'export-secrets-disabled-hint',
          ),
        if (_exportSecretsOn)
          _ExportCheckRow(
            keyName: 'export-secret-confirm',
            label: chrome.exportSecretConfirmCheck,
            labelKey: 'export-secret-confirm-label',
            on: _secretConfirmChecked,
            enabled: !_exporting,
            onChanged: (_) =>
                setState(() => _secretConfirmChecked = !_secretConfirmChecked),
          ),
        // 3. The array caveat, always shown (§D2 item 5, amendment 45's
        //    "surfaced in the export UI warning text" obligation).
        //    Informational, not a banner: the alarming confirm is the
        //    ON-direction row above.
        _ExportNote(
          text: chrome.exportArraySecretNote,
          keyName: 'export-array-note',
        ),
        // 4. The Export command.
        Padding(
          padding: EdgeInsets.only(top: paint.spacing.rowGap),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: _ExportButton(
              label: chrome.exportConfirmButton,
              keyName: 'export-confirm-button',
              hint: chrome.hintExport,
              onTap: _exportEnabled ? _onExport : null,
            ),
          ),
        ),
        // 5. The outcome. The ladder is exhaustive over the four
        //    terminal answers: core refusal, host-sink refusal, written
        //    copy, and the IO-06 cancel (which paints nothing). Once the
        //    busy flag is down, a core answer that carried text means the
        //    sink has already replied, so the three flags above pick
        //    the branch.
        if (_exporting)
          _ExportNote(text: chrome.exportBusy, keyName: 'export-busy'),
        if (settled && outcome != null) ...[
          if (refused)
            _ExportOutcome(
              headline: chrome.exportRefused,
              // The stable code is the pipeline's own value (amendment 26's
              // code-keyed channel), so it needs no chrome resource
              // of its own. The no-failure-no-text guard shape has no code to
              // name, and none is invented.
              detail: outcome.failure?.code,
              isError: true,
            )
          else if (_sinkCancelled)
            // IO-06: the user cancelled the host's save dialog. The core
            // produced a copy that was never written, so there is NO status
            // line at all — not even `exportDone`, which would claim a
            // write — and no state change.
            const SizedBox.shrink()
          else if (_sinkFailed case final AisetSinkOutcome failed)
            // The host's sink failed after the core was OK: an honest
            // code-keyed failure naming the host's own code. No label,
            // because no copy exists.
            _ExportOutcome(
              headline: chrome.exportRefused,
              detail: failed.failureCode,
              isError: true,
            )
          else ...[
            _ExportOutcome(
              headline: chrome.exportDone,
              detail: null,
              isError: false,
            ),
            // The amendment-45 label of the copy that was written.
            if (_labelFor(chrome, outcome) case final String label)
              _ExportNote(text: label, keyName: 'export-label'),
          ],
        ],

      ],
    );
  }
}

/// A panel note line: secondary text at the caption shape, matching the
/// shared scaffold's own hint posture (S4f: every painted line names
/// both a text shape and a palette role, never inheriting the tree default).
class _ExportNote extends StatelessWidget {
  const _ExportNote({required this.text, required this.keyName});

  final String text;
  final String keyName;

  @override
  Widget build(BuildContext context) {
    final paint = AisetPaint.of(context);
    return Padding(
      padding: EdgeInsets.only(top: paint.spacing.micro),
      child: Text(
        text,
        key: ValueKey<String>(keyName),
        style: paint.typography.caption
            .merge(TextStyle(color: paint.secondaryText)),
      ),
    );
  }
}

/// The headline + stable-code pair of one outcome line, under the single
/// `export-outcome` key so a host and a test read the terminal answer in one
/// place (the Doctor panel's `doctor-outcome` shape).
class _ExportOutcome extends StatelessWidget {
  const _ExportOutcome({
    required this.headline,
    required this.detail,
    required this.isError,
  });

  final String headline;
  final String? detail;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final paint = AisetPaint.of(context);
    final Color color = isError ? paint.error : paint.secondaryText;
    return Padding(
      padding: EdgeInsets.only(top: paint.spacing.rowGap),
      child: Column(
        key: const ValueKey<String>('export-outcome'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            headline,
            key: const ValueKey<String>('export-outcome-headline'),
            style: paint.typography.label.merge(TextStyle(color: color)),
          ),
          if (detail case final String code)
            Padding(
              padding: EdgeInsets.only(top: paint.spacing.micro),
              child: Text(
                code,
                key: const ValueKey<String>('export-outcome-code'),
                style: paint.typography.caption.merge(TextStyle(color: color)),
              ),
            ),
        ],
      ),
    );
  }
}

/// A checkbox-style row of the export ladder: the tick box and its label.
///
/// There is no Material `Checkbox` here on purpose (amendments 16/17): the
/// panel renders under a bare tree with no `MaterialApp`, and the public
/// presentation contract must not require a specific Material control. The
/// row publishes the same `Semantics(button, enabled, checked, label)`
/// shape the toolbar controls publish, which is what the UI-1/UI-2 test
/// suites read back through `tester.widget<Semantics>(key(name))`.
class _ExportCheckRow extends StatelessWidget {
  const _ExportCheckRow({
    required this.keyName,
    required this.label,
    required this.labelKey,
    required this.on,
    required this.enabled,
    required this.onChanged,
  });

  final String keyName;

  /// The row's localized label (an ARB resource).
  final String label;

  /// The key of the label `Text`.
  final String labelKey;

  final bool on;
  final bool enabled;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final paint = AisetPaint.of(context);
    final Color color =
        enabled ? paint.primaryText : paint.disabledText;
    return Padding(
      padding: EdgeInsets.only(top: paint.spacing.rowGap),
      child: Row(
        children: [
          // §40/LOC-02, ui-r2c: this row is the interactive half of
          // the export ladder (a tap toggles the option), and the tip is the
          // ONE expression its `Semantics` node publishes below. A
          // DISABLED row keeps its help on
          // purpose: the label of a disabled rung says
          // WHY it is unavailable, which is the most useful thing
          // a tooltip can say here, and §40's "disabled
          // state remains perceivable without the hint" is about the
          // greying, not about withholding the reason.
          AisetChromeTip.attach(
            context,
            tip: label,
            debugName: keyName,
            child: MouseRegion(
                cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: enabled ? () => onChanged(!on) : null,
                  child: Semantics(
                    key: ValueKey<String>(keyName),
                    button: true,
                    enabled: enabled,
                    checked: on,
                    label: label,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border.all(
                          color: enabled ? paint.border : paint.disabledText),
                      borderRadius: BorderRadius.circular(paint.radii.chip),
                    ),
                    child: SizedBox(
                      // The editor's own toggle-slot width, so the box
                      // aligns with the rest of the row grid.
                      width: paint.spacing.toggleSlot,
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                            vertical: paint.spacing.micro),
                        child: Text(
                          // The checked/unchecked glyph. Not chrome: the
                          // two states are a fixed typographic pair, like
                          // the row expander's +/- glyphs are for their
                          // own control.
                          on ? '[x]' : '[ ]',
                          textAlign: TextAlign.center,
                          style: paint.typography.label
                              .merge(TextStyle(color: color)),
                        ),
                      ),
                      ),
                    ),
                  ),
                ),
            ),
          ),
          SizedBox(width: paint.spacing.chipGap),
          Flexible(
            child: Text(
              label,
              key: ValueKey<String>(labelKey),
              style: paint.typography.label.merge(TextStyle(color: color)),
            ),
          ),
        ],
      ),
    );
  }
}

/// The panel's widgets-layer button: the same shape as the editor's
/// private `_FlatButton`, restated here because that class is private to the
/// `aiset_editor.dart` library and a sibling file is not part of it (a
/// shared primitive is a later refactor, not this slice).
/// `onTap == null` is the disabled state: greyed, no callback, no throw, and
/// never a simulated action (§D0).
class _ExportButton extends StatelessWidget {
  const _ExportButton({
    required this.label,
    required this.keyName,
    required this.onTap,
    this.hint,
  });

  final String label;
  final String keyName;
  final VoidCallback? onTap;

  /// The amendment-40 hint, published as the semantics label so a screen
  /// reader gets the reason without a tooltip.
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
              border:
                  Border.all(color: enabled ? paint.border : paint.disabledText),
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
