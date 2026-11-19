part of 'aiset_editor.dart';

// The status surfaces of the default editor (slice 3d) over
// the 3c toolbar: the extended status line (the last command
// outcome plus the honest document-state chips), the collapsible
// diagnostics panel, and the small helpers they share.
//
// Honesty rules this file implements:
//
//  * SPEC.md amendment 15's status surface MUST say unsaved /
//    conflict / failure; the dirty chip and the conflict chip do
//    that at all times, independently of the transient message
//    line (the conflict chip links to the banner — tapping it
//    re-surfaces a dismissed notice; the banner itself keeps its
//    single owner in `editor_toolbar.dart`, per the 3c ruling).
//  * A remembered validation that no longer describes the current
//    draft ([AisetEditorController.validationIsCurrent] false) is
//    announced as STALE instead of silently dropped
//    (amendment 17's stale-result rule).
//  * A snapshot that did not come straight from the file states
//    where it stands (`SPEC.md` amendment 28): the core's own
//    `loadedFrom` token is rendered verbatim — it is a
//    class name, not a value (`SPEC.md` amendment 26) — plus a
//    localized note.

// -- the status chips -----------------------------------------------------------

/// Which status chip owns the display of an invalid-on-disk
/// document, so the fact is shown EXACTLY once:
///
///  * [none] — the document is valid on disk; nothing shows.
///  * [note] — the source itself is absent (the
///    `startedEmpty` placeholder: `loadedFrom: 'empty'`), so
///    "invalid on disk" would be false in two words — the
///    status note owns the surface.
///  * [banner] — the snapshot itself reports invalid bytes
///    (`invalidOnDisk` and/or `loadedFrom: 'invalid'`) and the
///    tree-layer document banner shows the core's reason text.
///  * [chip] — the loaded state carries a problem the banner
///    does not (e.g. a fallback `loadedFrom: 'lkg'` whose
///    CURRENT source is invalid); a status chip says so and the
///    banner stays where the 3c wiring put it (absent,
///    because the snapshot is not itself invalid).
enum _InvalidOwnership { none, note, banner, chip }

/// The single decision point of the ownership rule above.
_InvalidOwnership _invalidOwnership(AisetSnapshot snapshot) {
  if (!snapshot.invalidOnDisk && snapshot.loadedFrom != 'invalid') {
    return snapshot.loadedFrom == 'empty'
        ? _InvalidOwnership.note
        : _InvalidOwnership.none;
  }
  // An invalid snapshot the tree layer would banner — UNLESS the
  // loaded state is the absent-document placeholder (R2-08:
  // "an absent source is not an invalid one", which the
  // bootstrap honors with `invalidOnDisk: false`; the defensive
  // conjunction keeps it a note for any producer).
  if (snapshot.loadedFrom == 'empty') return _InvalidOwnership.note;
  return snapshot.invalidReason.isEmpty
      ? _InvalidOwnership.chip
      : _InvalidOwnership.banner;
}

/// The localized note for a non-`file` [AisetSnapshot.loadedFrom], or
/// `null` for an ordinary file load. The core's token is
/// reported verbatim beside it on the status line.
String? _loadedFromNote(AppLocalizations chrome, String loadedFrom) =>
    switch (loadedFrom) {
      'file' => null,
      'empty' => chrome.noteLoadedFromEmpty,
      'lkg' => chrome.noteLoadedFromLkg,
      'invalid' => chrome.noteLoadedFromInvalid,
      _ => '${chrome.noteLoadedFromAdapter} ($loadedFrom)',
    };

// -- the extended status line ----------------------------------------------------

/// The status surfaces under the toolbar: the message line of the last
/// command (the 3c widget, unchanged owner of `toolbar-status`),
/// then the chip row — the conflict chip (which links to
/// the banner), the stale-validation notice, the non-`file`
/// loaded-from note, and the owned invalid-on-disk notice when
/// the tree-layer banner does not show it.
///
/// The UNSAVED state is deliberately NOT repeated here: the 3c
/// toolbar owns the dirty chip (`toolbar-dirty`), so this row adds
/// only the facts the toolbar does not carry.
class _StatusChips extends StatelessWidget {
  const _StatusChips({
    required this.controller,
    required this.ownership,
    required this.onConflictTap,
  });

  final AisetEditorController controller;

  /// The single-owner decision for the invalid-on-disk display,
  /// computed once by the editor state with [_invalidOwnership].
  final _InvalidOwnership ownership;

  /// Tapping the conflict chip re-surfaces the banner: it clears the
  /// presentation-only dismissal of the current conflict identity.
  /// When the banner already shows, this is a no-op (the hint
  /// says what it does).
  final VoidCallback onConflictTap;

  @override
  Widget build(BuildContext context) {
    final chrome = chromeOf(context);
    final paint = AisetPaint.of(context);
    final snapshot = controller.snapshot;
    final conflict = controller.conflict;
    final validation = controller.lastValidation;
    final note = snapshot == null
        ? null
        : _loadedFromNote(chrome, snapshot.loadedFrom);
    final chips = <Widget>[
      if (conflict != null)
        _TapArea(
          keyName: 'status-chip-conflict',
          hint: chrome.hintConflictChip,
          onTap: onConflictTap,
          child: _ChipBox(
            label: chrome.statusConflict,
            foreground: paint.error,
            keyName: 'status-chip-conflict-label',
          ),
        ),
      if (validation != null && !controller.validationIsCurrent(validation))
        _ChipBox(
          label: chrome.statusValidationStale,
          foreground: paint.secondaryText,
          keyName: 'status-chip-stale',
          hint: chrome.statusValidationStale,
        ),
      if (note != null)
        _ChipBox(
          label: note,
          foreground: paint.secondaryText,
          keyName: 'status-note-loaded',
          hint: '${chrome.statusLoadedFrom}: '
              '${snapshot!.loadedFrom}',
        ),
      if (snapshot != null && ownership == _InvalidOwnership.chip)
        _ChipBox(
          label: chrome.indicatorInvalid,
          foreground: paint.error,
          keyName: 'status-chip-invalid',
          hint: chrome.indicatorInvalid,
        ),
    ];
    if (chips.isEmpty) {
      return SizedBox(
          width: paint.spacing.controlGap, height: paint.spacing.formGap);
    }
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: paint.spacing.edge),
      child: Wrap(
        key: const ValueKey<String>('status-chips'),
        spacing: paint.spacing.chipGap,
        runSpacing: paint.spacing.formGap,
        children: chips,
      ),
    );
  }
}

// -- the diagnostics panel ---------------------------------------------------------

/// The collapsible diagnostics list (`SPEC.md` amendment 15 "errors
/// with path and reveal/focus"): every issue of the CURRENT
/// snapshot (the document state the service reported for THIS
/// principal) plus every issue of the remembered draft validation,
/// when that validation is still current — a stale answer
/// describes a candidate that no longer exists and
/// is replaced by the stale chip instead.
///
/// Each row: the severity word (the full text IS the icon, so
/// nothing rides on a color alone), the path, the CORE's own message
/// (rule-named, value-free — `AisetIssue`'s contract), the source
/// position when the snapshot's raw source is visible to this
/// principal, and a REVEAL button that focuses the tree row
/// through [AisetEditorController.revealPath] (the same controller
/// path a search hit takes; a redacted pointer answers with the
/// honest reason and reveals nothing).
class _DiagnosticsPanel extends StatelessWidget {
  const _DiagnosticsPanel({
    required this.controller,
    required this.entries,
    required this.expanded,
    required this.onToggle,
    required this.onReveal,
  });

  final AisetEditorController controller;
  final List<_DiagnosticEntry> entries;
  final bool expanded;
  final VoidCallback onToggle;
  final void Function(String path) onReveal;

  @override
  Widget build(BuildContext context) {
    final chrome = chromeOf(context);
    final paint = AisetPaint.of(context);
    final rawVisible = controller.snapshot?.rawSourceVisible ?? false;
    return Column(
      key: const ValueKey<String>('diagnostics-panel'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: paint.spacing.edge),
          child: _TapArea(
            keyName: 'diagnostics-toggle',
            hint: chrome.hintDiagnosticsToggle,
            onTap: onToggle,
            child: Text(
              '${expanded ? chrome.glyphExpanded : chrome.glyphCollapsed} '
              '${chrome.diagnosticsTitle} (${entries.length})',
              key: const ValueKey<String>('diagnostics-title'),
              // S4f: a panel header is PRIMARY text of its panel.
              style: paint.typography.sectionHeader
                  .merge(TextStyle(color: paint.primaryText)),
            ),
          ),
        ),
        if (expanded)
          for (final entry in entries.indexed)
            _DiagnosticRow(
              key: ValueKey<String>('diagnostics-row:${entry.$1}'),
              entry: entry.$2,
              showPosition: rawVisible,
              onReveal: onReveal,
            ),
      ],
    );
  }
}

/// One diagnostics row: which list the issue came from, the
/// severity word, the path, the core message, the optional source
/// position, and the reveal affordance.
class _DiagnosticRow extends StatelessWidget {
  const _DiagnosticRow({
    super.key,
    required this.entry,
    required this.showPosition,
    required this.onReveal,
  });

  final _DiagnosticEntry entry;

  /// Whether the raw source position may be shown for this
  /// principal (SEC-01: a redacted snapshot has no visible
  /// source, so its line/column stay undisclosed).
  final bool showPosition;

  final void Function(String path) onReveal;

  @override
  Widget build(BuildContext context) {
    final chrome = chromeOf(context);
    final paint = AisetPaint.of(context);
    final issue = entry.issue;
    final severity = issue.severity == AisetSeverity.error
        ? chrome.severityError
        : chrome.severityWarning;
    final pathLabel =
        issue.path.isEmpty ? chrome.labelRoot : issue.path;
    return Padding(
      padding: EdgeInsets.symmetric(
          horizontal: paint.spacing.gutter, vertical: paint.spacing.micro),
      child: Wrap(
        spacing: paint.spacing.chipGap,
        runSpacing: paint.spacing.formGap,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          _ChipBox(
            label: severity,
            foreground: issue.severity == AisetSeverity.error
                ? paint.error
                : paint.secondaryText,
            keyName: 'diagnostics-kind:${entry.key}',
          ),
          Text(
            '${entry.origin}: $pathLabel — ${issue.message}',
            key: ValueKey<String>('diagnostics-text:${entry.key}'),
            // S4f: the issue line is secondary text; it names its
            // role instead of inheriting the tree default.
            style: paint.typography.caption
                .merge(TextStyle(color: paint.secondaryText)),
          ),
          if (issue.line != null)
            Text(
              showPosition
                  ? '${chrome.issuePositionLabel} '
                      '${issue.line}:${issue.column ?? 0}'
                  : chrome.issuePositionHidden,
              key: ValueKey<String>('diagnostics-position:${entry.key}'),
              style: paint.typography.label
                  .merge(TextStyle(color: paint.secondaryText)),
            ),
          _TapArea(
            keyName: 'diagnostics-reveal:${entry.key}',
            hint: chrome.hintIssueReveal,
            onTap: () => onReveal(issue.path),
            child: _ChipBox(
              label: chrome.actionReveal.toUpperCase(),
              // S4f-accent (the third, optional site): the
              // barrier's "diagnostics REVEAL chip" is an
              // interactive affordance, so it carries the
              // accent. The chip paints no fill, and the shipped
              // accent clears AA on both the page and white.
              foreground: paint.accent,
              keyName: 'diagnostics-reveal-label:${entry.key}',
            ),
          ),
        ],
      ),
    );
  }
}

/// One diagnostics entry: the core's own issue, which list it came
/// from, and a stable key.
@immutable
final class _DiagnosticEntry {
  const _DiagnosticEntry({
    required this.issue,
    required this.origin,
    required this.key,
  });

  /// The core's issue, rendered verbatim (rule + pointer +
  /// message; never a configured value).
  final AisetIssue issue;

  /// The chrome label of the list this issue came from.
  final String origin;

  /// The widget key token of this entry.
  final String key;
}

/// The diagnostics entries: the snapshot's document
/// issues first, then the CURRENT validation's draft issues, then
/// the issues of a refused or partially-failed Apply.
///
/// The third list is what keeps an apply refusal
/// visible: `applyPending` CLEARS the remembered
/// validation when it refuses, so without this the panel would
/// go empty exactly when the user needs the reason.
/// An issue appearing in more than one list (e.g. the same
/// `maximum` error) renders once — de-duplicated by
/// path+rule+severity.
List<_DiagnosticEntry> _diagnosticsOf(
  AppLocalizations chrome,
  AisetSnapshot snapshot,
  AisetPendingValidation? validation,
  AisetApplyOutcome? apply,
) {
  final out = <_DiagnosticEntry>[];
  final seen = <String>{};

  void add(AisetIssue issue, String origin, String prefix) {
    final dedupe = '${issue.path}\u0000${issue.rule}\u0000${issue.severity.label}';
    if (!seen.add(dedupe)) return;
    out.add(_DiagnosticEntry(issue: issue, origin: origin, key: '$prefix:${out.length}'));
  }

  for (final issue in snapshot.issues) {
    add(issue, chrome.diagnosticsOriginDocument, 'doc');
  }
  if (validation != null) {
    for (final issue in validation.issues) {
      add(issue, chrome.diagnosticsOriginDraft, 'draft');
    }
  }
  if (apply != null &&
      apply.status != AisetApplyStatus.applied &&
      apply.write != null) {
    for (final issue in apply.write!.issues) {
      add(issue, chrome.diagnosticsOriginApply, 'apply');
    }
  }
  return out;
}
