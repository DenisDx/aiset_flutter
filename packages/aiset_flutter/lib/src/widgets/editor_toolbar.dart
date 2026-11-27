part of 'aiset_editor.dart';

// The draft/apply toolbar, the pending-draft panel and the
// revision-conflict banner of the default editor
// (`SPEC.md` amendments 8, 15 and 26, slice 3c).
//
// HUI-09: every button here calls a CONTROLLER command and
// nothing else — the controller forwards to the full [AisetService]
// pipeline, which re-checks authorization, revisions,
// validation and preservation. A disabled button is
// a RENDER hint only; it never grants or withholds a write,
// and no visible button replaces a service check.
//
// Amendment 8's concurrency rule shapes the whole surface: there is
// NO automatic retry anywhere in this file. A refused apply
// reports and stops; a `REVISION_CONFLICT` sets the controller's
// conflict state, PRESERVES the draft, and the banner offers exactly
// two honest choices — reread and keep the draft (the next
// Validate/Apply re-checks it against the fresh revision),
// or dismiss the notice while the draft stays staged.

// -- the toolbar ------------------------------------------------------------

/// The header bar: Validate / Apply / Revert / Reload, the
/// `toolbar-operations` document-operations overflow (slice UI-1),
/// the dirty indicator and the class of the last apply result.
///
/// TODO(l10n-hints): stage-5 acceptance for amendments
/// 40/44 — every control this file
/// owns (the four toolbar buttons, the dirty chip, the draft-panel
/// toggle/clear/per-row remove, the banner's two actions)
/// gets a hover/long-press `Tooltip` (Overlay-based, arriving
/// with the 3e-ii shells) whose text is the SAME localized
/// `hint*` resource already published to
/// semantics. The hint RESOURCES all exist since slice 3e-i;
/// only the tooltip presentation is deferred, and full hint
/// coverage is explicitly a later slice.
///
/// Enabled states (`SPEC.md` amendment 15, served from
/// the controller's documented permission conjunctions):
///
///  * Validate — [AisetEditorController.canValidate];
///  * Apply — a non-empty draft AND [AisetEditorController.canWrite];
///  * Revert — a non-empty draft;
///  * Reload — always (a read command; the service answers for a
///    principal that may not reread).
///
/// The result chip carries the outcome CLASS
/// (`applied`/`apply_failed`/`uncertain`/`conflict`/`refused`) plus the
/// stable `SPEC.md` amendment 26 code of the failure whenever the
/// service reported one — never a configured value.
class _DraftToolbar extends StatelessWidget {
  const _DraftToolbar({
    required this.controller,
    required this.onApply,
    required this.onValidate,
    required this.onReload,
    required this.onSourceToggle,
    required this.operationsExpanded,
    required this.onOperationsToggle,
    this.onDoctor,
    this.onExport,
    this.onImport,
    this.onLkg,
  });

  final AisetEditorController controller;

  /// The command hooks, injected so the widget stays a pure
  /// presentation of controller state (the editor state owns the
  /// busy flag and the outcome chip). Each hook fires its async
  /// controller command and returns.
  final VoidCallback onApply;
  final VoidCallback onValidate;
  final VoidCallback onReload;

  /// Opens/closes the read-only raw source panel (slice 4d,
  /// `SPEC.md` amendment 14). Kept in the run exactly where 4d
  /// placed it — only the toolbar's LAST-child rule moved to
  /// [onOperationsToggle] (slice UI-1), and the Wrap still lays out this
  /// button at the same position because a `Wrap` places earlier
  /// children without regard to later ones.
  ///
  /// Always enabled: the view grants nothing the
  /// principal's permissions do not already give (the
  /// controller answers `null` for a source the
  /// projection withholds, and the panel renders the honest
  /// "not available" note instead of a value).
  final VoidCallback onSourceToggle;

  /// Whether the `toolbar-operations` overflow is expanded
  /// (slice UI-1, `proposal_stage4_service_operations.md` §D0). The
  /// state lives in the editor `State` (not here) so a
  /// reload, a controller swap and a tree-body tap can all
  /// reset it — the existing lifecycle pattern.
  final bool operationsExpanded;

  /// Toggles the `toolbar-operations` overflow (the four
  /// document operations: Import/Export/Doctor/Last known good).
  /// Listed LAST so the existing command run — Validate/Apply/
  /// Revert/Reload/Source — and its pinned narrow-surface
  /// wrap keep their placement (this supersedes the 4d
  /// "Source is last" rule; the Source button's own behavior is
  /// unchanged).
  final VoidCallback onOperationsToggle;

  /// Opens/closes the read-only Doctor diagnosis panel (slice UI-2a,
  /// `SPEC.md` amendment 14, §D3). NULLABLE so a host or a
  /// test that constructs the toolbar without the Doctor seam still
  /// compiles; `null` keeps the entry DISABLED — §D0's rule that an
  /// unwired command is a disabled command, never a fake one.
  final VoidCallback? onDoctor;

  /// Opens/closes the Export panel (slice UI-3, §D2). NULLABLE for
  /// the same §D0 reason as [onDoctor]: with no host sink
  /// seam the owner passes `null` and the entry stays disabled.
  final VoidCallback? onExport;

  /// Opens/closes the Import panel (slice UI-4a, §D1). NULLABLE for the
  /// same §D0 reason as [onExport]: with no host reader seam the owner
  /// passes `null` and the entry stays disabled with the
  /// `hintImportDisabled` hint, so the UI-1 pins keep holding.
  final VoidCallback? onImport;

  /// Opens/closes the Last-known-good panel (slice UI-5, §D4). NULLABLE for
  /// the same §D0 reason as [onDoctor]: `AisetEditor` passes it
  /// UNCONDITIONALLY because the command needs no host seam (a live read-only
  /// query), and `null` here only serves a host or test that constructs
  /// the toolbar without the command at all.
  final VoidCallback? onLkg;

  @override
  Widget build(BuildContext context) {
    final chrome = chromeOf(context);
    final paint = AisetPaint.of(context);
    final dirty = controller.isDirty;
    return Padding(
      padding: EdgeInsets.symmetric(
          horizontal: paint.spacing.edge, vertical: paint.spacing.rowGap),
      child: Column(
        // The toolbar is a body-slot child of
        // the editor's own scroll; it takes exactly the
        // height of the command run plus the open overflow list.
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: paint.spacing.controlGap,
            runSpacing: paint.spacing.rowGap,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _FlatButton(
                label: chrome.actionValidate,
                keyName: 'toolbar-validate',
                hint: chrome.hintValidate,
                onTap: controller.canValidate ? onValidate : null,
              ),
              _FlatButton(
                label: chrome.actionApply,
                keyName: 'toolbar-apply',
                hint: chrome.hintApply,
                onTap: dirty && controller.canWrite ? onApply : null,
              ),
              _FlatButton(
                label: chrome.actionRevert,
                keyName: 'toolbar-revert',
                hint: chrome.hintRevert,
                onTap: dirty ? controller.revert : null,
              ),
              _FlatButton(
                label: chrome.actionReload,
                keyName: 'toolbar-reload',
                hint: chrome.hintReload,
                onTap: onReload,
              ),
              _FlatButton(
                label: chrome.actionShowSource,
                keyName: 'toolbar-source',
                hint: chrome.hintSourceToggle,
                onTap: onSourceToggle,
              ),
              _FlatButton(
                label: chrome.actionOperations,
                keyName: 'toolbar-operations',
                hint: chrome.hintOperations,
                onTap: onOperationsToggle,
              ),
              if (dirty)
                _ChipBox(
                  label: chrome.toolbarDirty,
                  foreground: paint.error,
                  keyName: 'toolbar-dirty',
                  hint: chrome.hintToolbarDirty,
                ),
            ],
          ),
          // The overflow list: the four document
          // operations, inline under the command run they
          // belong to (§D0's no-route fallback shape — the
          // same keys, the same semantics, no overlay).
          // It renders ONLY while expanded,
          // and it is deliberately NOT a `Wrap` child: an open
          // list must not re-place the pinned command run.
          if (operationsExpanded)
            _OperationsMenu(
              onDoctor: onDoctor,
              onExport: onExport,
              onImport: onImport,
              onLkg: onLkg,
              onOperationsToggle: onOperationsToggle,
            ),
        ],
      ),
    );
  }
}

/// The inline `toolbar-operations` command list (slices
/// UI-1/UI-2a/UI-2b/UI-3/UI-4a/UI-5): the four document operations of
/// `SPEC.md` amendment 14 — Import JSON5, Export JSON5, Doctor, Last known
/// good.
///
/// Doctor (UI-2a) and LKG (UI-5) are SEAMLESS universal commands: their core
/// surface is a call the editor already has
/// (`doctor`/`loadLkg`), so `AisetEditor` wires their callbacks
/// unconditionally and the entry is enabled for every principal. Per-principal
/// gating belongs to the CALL, not to the chrome: the service
/// THROWS `FORBIDDEN` and the panel renders it (§D0, HUI-09).
///
/// Import and Export are the opposite kind: they need a
/// host-injected seam (a reader, a sink) that the library must not
/// fake. With no seam the owner passes `null` and the entry stays
/// PRESENT-BUT-DISABLED with the hint naming the missing seam (§D0 "no seam
/// means a disabled command, never a fake") — never hidden, so amendment 12's
/// "mandatory in all three modes" keeps holding.
///
/// A disabled `_FlatButton` carries NO callback at all, so tapping an
/// entry can do nothing — it never throws, never logs, and never simulates a
/// picker. Its semantics hint is the `hint*Disabled` resource naming exactly
/// what is missing, which is the honest affordance §D0 asks for.
///
/// Per-principal enablement (`canWrite`/`canValidate`, `principal.has(...)`,
/// the `getTree` map) is ADVISORY chrome where a slice uses it at all;
/// the service re-checks every call verbatim regardless (HUI-09).
class _OperationsMenu extends StatelessWidget {
  const _OperationsMenu({
    required this.onOperationsToggle,
    this.onDoctor,
    this.onExport,
    this.onImport,
    this.onLkg,
  });

  /// Opens/closes the Doctor panel; `null` renders the entry
  /// disabled (see the class doc).
  final VoidCallback? onDoctor;

  /// Opens/closes the Export panel (slice UI-3, §D2); `null` renders
  /// the entry disabled with the `hintExportDisabled` ARB hint (§D0).
  final VoidCallback? onExport;

  /// Opens/closes the Import panel (slice UI-4a, §D1); `null` renders the
  /// entry disabled with the `hintImportDisabled` ARB hint (§D0:
  /// a missing host reader seam is a disabled command, never a fake).
  final VoidCallback? onImport;

  /// Opens/closes the Last-known-good panel (slice UI-5, §D4); `null` renders
  /// the entry disabled. `AisetEditor` passes it unconditionally —
  /// the command has no host seam, so unlike Import/Export its
  /// enablement never depends on one (§D4: always available,
  /// run on demand).
  final VoidCallback? onLkg;

  /// Closes the list itself — an enabled entry selects a command, so
  /// the list must not stay open under the panel it just
  /// opened (§D0).
  final VoidCallback onOperationsToggle;

  @override
  Widget build(BuildContext context) {
    final chrome = chromeOf(context);
    final paint = AisetPaint.of(context);
    // One entry per command, in the pinned §B order.
    // `hint`/`onTap` travel together: an entry with a callback
    // shows its real hint, an unwired one shows the
    // ARB line naming what is missing.
    final entries = <_OperationEntry>[
      (
        label: chrome.actionImport,
        keyName: 'operations-import',
        // Slice UI-4a: the entry goes live when the host wires a reader
        // seam (`AisetEditor.importReader`); with no seam the owner
        // passes `null` and the entry stays disabled with the
        // `hintImportDisabled` ARB hint (§D0).
        hint: onImport == null ? chrome.hintImportDisabled : chrome.hintImport,
        // §D0: an enabled entry closes the list and opens
        // its panel, in that order.
        onTap: onImport == null
            ? null
            : () {
                onOperationsToggle();
                onImport!();
              },
      ),
      (
        label: chrome.actionExport,
        keyName: 'operations-export',
        hint: onExport == null ? chrome.hintExportDisabled : chrome.hintExport,
        // §D0: an enabled entry closes the list and opens
        // its panel, in that order.
        onTap: onExport == null
            ? null
            : () {
                onOperationsToggle();
                onExport!();
              },
      ),
      (
        label: chrome.actionDoctor,
        keyName: 'operations-doctor',
        hint: onDoctor == null ? chrome.hintDoctorDisabled : chrome.hintDoctor,
        // §D0: an enabled entry closes the list and opens
        // its panel, in that order — the list must not
        // stay open under the report it just requested.
        onTap: onDoctor == null
            ? null
            : () {
                onOperationsToggle();
                onDoctor!();
              },
      ),
      (
        label: chrome.actionLkg,
        keyName: 'operations-lkg',
        // Slice UI-5: the entry goes LIVE. LKG has NO host seam (§D4: "always
        // available, run on demand" — a live read-only query), so unlike
        // Import/Export its enablement is not "a seam is non-null";
        // `AisetEditor` wires `onLkg` unconditionally and only a host that
        // omits the command entirely gets the disabled entry. A principal
        // without `settings_load_lkg` STILL gets the enabled entry: `loadLkg`
        // THROWS `FORBIDDEN` and the panel renders it (§D0,
        // exactly the Doctor entry's posture).
        hint: onLkg == null ? chrome.hintLkgDisabled : chrome.hintLkg,
        // §D0: an enabled entry closes the list and opens
        // its panel, in that order.
        onTap: onLkg == null
            ? null
            : () {
                onOperationsToggle();
                onLkg!();
              },
      ),
    ];
    return Padding(
      padding: EdgeInsets.only(top: paint.spacing.rowGap),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border.all(color: paint.border),
          borderRadius: BorderRadius.circular(paint.radii.button),
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(
              horizontal: paint.spacing.inset,
              vertical: paint.spacing.micro),
          child: Column(
            key: const ValueKey<String>('operations-menu'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final entry in entries)
                _FlatButton(
                  label: entry.label,
                  keyName: entry.keyName,
                  hint: entry.hint,
                  onTap: entry.onTap,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One `toolbar-operations` row of the inline list: the
/// label, its stable key, the semantics hint, and the command
/// (`null` = disabled, §D0). Grouping them keeps
/// "an enabled entry has its real hint" one
/// decision instead of two that can drift.
typedef _OperationEntry =
    ({String keyName, String label, String hint, VoidCallback? onTap});

/// The status line under the toolbar: the class of the last
/// Validate / Apply / Reload answer, with the stable
/// error code of the failure when the service reported one
/// (`SPEC.md` amendment 26 — user-facing messages are keyed by
/// code, the code itself is transport-neutral text).
class _StatusLine extends StatelessWidget {
  const _StatusLine({this.text, this.isError = false});

  /// The rendered message, `null` renders nothing.
  final String? text;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final paint = AisetPaint.of(context);
    final message = text;
    if (message == null) {
      return SizedBox(
          width: paint.spacing.controlGap, height: paint.spacing.formGap);
    }
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: paint.spacing.edge),
      child: Text(
        message,
        key: const ValueKey<String>('toolbar-status'),
        style: paint.typography.caption.merge(
            TextStyle(color: isError ? paint.error : paint.secondaryText)),
      ),
    );
  }
}

/// The apply-outcome class label, and the stable code when
/// the answer carries a failure (`SPEC.md` amendments 8 and 26).
String _applyStatusText(AppLocalizations chrome, AisetApplyOutcome outcome) {
  final code = outcome.failure?.code ?? outcome.write?.failure?.code;
  final label = switch (outcome.status) {
    AisetApplyStatus.applied => chrome.statusApplied,
    AisetApplyStatus.applyFailed => chrome.statusApplyFailed,
    AisetApplyStatus.uncertain => chrome.statusUncertain,
    AisetApplyStatus.conflict => chrome.statusConflict,
    AisetApplyStatus.refused => chrome.statusRefused,
  };
  return code == null ? label : '$label ($code)';
}

// -- the pending-draft panel --------------------------------------------------

/// The collapsible staged-operation list: every staged operation
/// in BATCH ORDER with its kind, pointer and draft text, a per-row
/// remove, and a clear-all.
///
/// The order IS the batch order (`SPEC.md` amendment 8: operations
/// apply sequentially to one candidate, so a later one sees an
/// earlier one) — the panel renders the list the service
/// will receive, which is what makes a create-then-fill draft
/// reviewable. `removeStaged(index)` addresses a position of exactly
/// this list, so the row order shown here is the order the command
/// uses.
///
/// Amendment 44 masking covers this surface too: a staged value text
/// whose position (or container row) the current model flags as a
/// secret renders as the fixed mask instead of the submitted text.
class _DraftPanel extends StatelessWidget {
  const _DraftPanel({
    required this.controller,
    required this.model,
    required this.expanded,
    required this.onToggle,
  });

  final AisetEditorController controller;
  final _TreeModel model;
  final bool expanded;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final chrome = chromeOf(context);
    final paint = AisetPaint.of(context);
    final staged = controller.pendingOperations;
    return Column(
      key: const ValueKey<String>('draft-panel'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: paint.spacing.edge),
          child: Row(
            children: [
              _TapArea(
                keyName: 'draft-toggle',
                hint: chrome.hintDraftToggle,
                onTap: onToggle,
                child: Text(
                  '${expanded ? chrome.glyphExpanded : chrome.glyphCollapsed} '
                  '${chrome.draftTitle} (${staged.length})',
                  key: const ValueKey<String>('draft-title'),
                  // S4f: a panel header is PRIMARY text of its panel.
                  style: paint.typography.sectionHeader
                      .merge(TextStyle(color: paint.primaryText)),
                ),
              ),
              if (staged.isNotEmpty) ...[
                SizedBox(width: paint.spacing.controlGap),
                _FlatButton(
                  label: chrome.draftClear,
                  keyName: 'draft-clear',
                  hint: chrome.hintDraftClear,
                  onTap: controller.clearStaged,
                ),
              ],
            ],
          ),
        ),
        if (expanded)
          for (var index = 0; index < staged.length; index++)
            _DraftRow(
              index: index,
              operation: staged[index],
              masked: _secretMaskOperation(model, staged[index]),
              controller: controller,
            ),
      ],
    );
  }
}

/// One draft row: the ordered index, the operation summary and
/// its remove button.
class _DraftRow extends StatelessWidget {
  const _DraftRow({
    required this.index,
    required this.operation,
    required this.masked,
    required this.controller,
  });

  final int index;
  final AisetOperation operation;
  final bool masked;
  final AisetEditorController controller;

  @override
  Widget build(BuildContext context) {
    final chrome = chromeOf(context);
    final paint = AisetPaint.of(context);
    return Padding(
      padding: EdgeInsets.symmetric(
          horizontal: paint.spacing.gutter, vertical: paint.spacing.micro),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              '$index. ${_describeOperation(chrome, operation, maskValue: masked)}',
              key: ValueKey<String>('draft-row:$index'),
              // S4f: a draft row is a secondary line; it names
              // its role rather than inheriting the tree default.
              style: paint.typography.caption
                  .merge(TextStyle(color: paint.secondaryText)),
            ),
          ),
          _TapArea(
            keyName: 'draft-remove:$index',
            hint: chrome.hintDraftRemove,
            onTap: () => controller.removeStaged(index),
            child: Text(
              chrome.draftRemove,
              style: paint.typography.caption
                  .merge(TextStyle(color: paint.secondaryText)),
            ),
          ),
        ],
      ),
    );
  }
}

// -- the revision-conflict banner ---------------------------------------------

/// The persistent conflict surface of `SPEC.md`
/// amendment 8: the stored-vs-editor revisions and the two honest
/// actions — Reload (adopt the fresh source, the DRAFT IS KEPT) or
/// keep-staged (dismiss the notice, the draft and the
/// source both stay as they are).
///
/// The controller owns the conflict STATE; dismissal is
/// presentation only, and it is remembered per conflict identity
/// (`_conflictKey`) so a NEW conflict always re-surfaces. Nothing
/// here re-applies anything: amendment 8 forbids
/// automatically applying a stale draft over a fresh document, and an
/// adopted reread still needs the user's own Validate/Apply
/// for the re-check on the new revision.
class _ConflictBanner extends StatelessWidget {
  const _ConflictBanner({
    required this.conflict,
    required this.onAdopt,
    required this.onKeepStaged,
  });

  final AisetConflictState conflict;
  final Future<void> Function() onAdopt;
  final VoidCallback onKeepStaged;

  @override
  Widget build(BuildContext context) {
    final chrome = chromeOf(context);
    final paint = AisetPaint.of(context);
    final stored = conflict.storedRevision ?? conflict.failure.code;
    return Padding(
      padding: EdgeInsets.symmetric(
          horizontal: paint.spacing.inset, vertical: paint.spacing.rowGap),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border.all(color: paint.error),
          borderRadius: BorderRadius.circular(paint.radii.button),
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(
              horizontal: paint.spacing.edge,
              vertical: paint.spacing.bannerPadding),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                chrome.conflictTitle,
                key: const ValueKey<String>('conflict-title'),
                style: paint.typography.sectionHeader
                    .merge(TextStyle(color: paint.error)),
              ),
              Text(
                '${chrome.conflictStoredLabel}: $stored\n'
                '${chrome.conflictEditorLabel}: ${conflict.editorRevision}',
                key: const ValueKey<String>('conflict-revisions'),
                // S4f: the revision line is a secondary line under an
                // error-titled banner; it names its role.
                style: paint.typography.caption
                    .merge(TextStyle(color: paint.secondaryText)),
              ),
              Padding(
                padding: EdgeInsets.only(top: paint.spacing.rowGap),
                child: Wrap(
                  spacing: paint.spacing.controlGap,
                  runSpacing: paint.spacing.rowGap,
                  children: [
                    _FlatButton(
                      label: chrome.actionAdopt,
                      keyName: 'conflict-adopt',
                      hint: chrome.hintAdopt,
                      onTap: onAdopt,
                    ),
                    _FlatButton(
                      label: chrome.actionKeepStaged,
                      keyName: 'conflict-keep',
                      hint: chrome.hintKeepStaged,
                      onTap: onKeepStaged,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The identity of a conflict state: two revisions, no values
/// (`SPEC.md` amendments 26 and 36 — a revision token is a hash and
/// is safe to render and to key a dismissal on).
String _conflictKey(AisetConflictState conflict) =>
    '${conflict.editorRevision}|${conflict.storedRevision}';
