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

/// The header bar: Validate / Apply / Revert / Reload, the dirty
/// indicator and the class of the last apply result.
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
  });

  final AisetEditorController controller;

  /// The command hooks, injected so the widget stays a pure
  /// presentation of controller state (the editor state owns the
  /// busy flag and the outcome chip). Each hook fires its async
  /// controller command and returns.
  final VoidCallback onApply;
  final VoidCallback onValidate;
  final VoidCallback onReload;

  @override
  Widget build(BuildContext context) {
    final chrome = chromeOf(context);
    final paint = AisetPaint.of(context);
    final dirty = controller.isDirty;
    return Padding(
      padding: EdgeInsets.symmetric(
          horizontal: paint.spacing.edge, vertical: paint.spacing.rowGap),
      child: Wrap(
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
          if (dirty)
            _ChipBox(
              label: chrome.toolbarDirty,
              foreground: paint.error,
              keyName: 'toolbar-dirty',
              hint: chrome.hintToolbarDirty,
            ),
        ],
      ),
    );
  }
}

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
