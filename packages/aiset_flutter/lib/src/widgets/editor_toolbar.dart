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

/// The header bar: the PRIMARY `toolbar-apply` action ("Apply changes
/// (N)", N being the staged-operation count), the SECONDARY
/// `toolbar-revert` action ("Discard"), the neutral
/// `toolbar-validate` command, the two overflows
/// (`toolbar-document` since `proposal_1.md` VISUAL row 1, and the
/// `toolbar-operations` document-operations overflow of slice UI-1),
/// the dirty indicator and the class of the last apply result.
///
/// `proposal_1.md` VISUAL row 1 (second half) is what orders and
/// weights this row: the routine decisions — check the draft,
/// apply it, or throw it away — sit on the top level, and the
/// document-level READ tools (Source, Reload) move into the
/// `toolbar-document` overflow with them. Emphasis is carried by the
/// theme's own tokens (see [_ToolbarEmphasis]): no new palette color,
/// no Material leaf control (amendments 17 and 47), no icon-only
/// affordance.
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
///  * Apply changes — a non-empty draft AND
///    [AisetEditorController.canWrite];
///  * Discard (key `toolbar-revert`) — a non-empty draft;
///  * Reload — always (a read command; the service answers for a
///    principal that may not reread);
///  * Source — always (a read command; the view grants nothing
///    the principal's permissions do not already give).
///
/// The result chip carries the outcome CLASS
/// (`applied`/`apply_failed`/`uncertain`/`conflict`/`refused`) plus the
/// stable `SPEC.md` amendment 26 code of the failure whenever the
/// service reported one — never a configured value.
class _DraftToolbar extends StatefulWidget {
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
  /// `SPEC.md` amendment 14). Since `proposal_1.md` VISUAL row 1 the
  /// button is an entry of the `toolbar-document` overflow rather
  /// than a top-level command; its own behavior is unchanged.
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
  /// reset it — the existing lifecycle pattern. The
  /// `toolbar-document` overflow's own open bit is
  /// deliberately the toolbar's (see [_DraftToolbarState]): that
  /// state is pure presentation and the editor's
  /// §D0 close hooks (reload, body tap-outside) belong to the
  /// operations list alone.
  final bool operationsExpanded;

  /// Toggles the `toolbar-operations` overflow (the four
  /// document operations: Import/Export/Doctor/Last known good).
  /// Listed LAST so the routine command run — Validate /
  /// Apply changes (N) / Discard / Document tools — and its
  /// pinned narrow-surface wrap keep their placement. The
  /// 4d "Source is last" rule went first to slice UI-1 and then
  /// to the `toolbar-document` overflow; the Source and Reload
  /// buttons' own behavior is unchanged.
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
  State<_DraftToolbar> createState() => _DraftToolbarState();
}

/// The state of the toolbar: the one open/closed bit of
/// the `toolbar-document` overflow — no such bit lived
/// here while the row had a single overflow, because that one is
/// editor-owned.
class _DraftToolbarState extends State<_DraftToolbar> {
  /// Whether the `toolbar-document` overflow list is open.
  bool _documentToolsExpanded = false;

  /// The staged-operation count the primary action renders.
  int get _stagedCount => widget.controller.stagedOperations.length;

  /// Toggles the `toolbar-document` inline list. Opening is pure
  /// presentation — both entries are always-enabled read commands
  /// with no seam and no fetch — so this owns exactly one bit.
  void _toggleDocumentTools() {
    setState(() => _documentToolsExpanded = !_documentToolsExpanded);
  }

  /// Selecting a document tool closes the list it came from (§D0's
  /// rule for the operations list, applied to the new one): the
  /// panel the entry opens is a body-slot sibling of the toolbar,
  /// so an open list under it would be stale chrome.
  void _closeDocumentTools() {
    if (!_documentToolsExpanded) return;
    setState(() => _documentToolsExpanded = false);
  }

  @override
  void didUpdateWidget(covariant _DraftToolbar oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A controller swap is a different document: the open list is
    // per-document presentation state and closes with everything
    // else, exactly the editor's own rule for the operations
    // overflow (which it owns and therefore resets itself).
    if (oldWidget.controller != widget.controller) _closeDocumentTools();
  }

  @override
  Widget build(BuildContext context) {
    final chrome = chromeOf(context);
    final paint = AisetPaint.of(context);
    final controller = widget.controller;
    final dirty = controller.isDirty;
    // The primary action's COUNT is data from the controller, not
    // chrome text: the ARB carries the bare label and the
    // toolbar appends `(N)` — so no message in the table needs
    // an ICU placeholder (`proposal_1.md` VISUAL row 1's
    // "Apply changes (1)"). The count renders at 0 too, so the
    // disabled primary action still reads as the same label with
    // the same shape (pinned by `editor_ui1_scaffold_test`
    // UI1-EMP-02).
    final applyLabel =
        '${chrome.actionApplyChanges} ($_stagedCount)';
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
              _ToolbarButton(
                label: chrome.actionValidate,
                keyName: 'toolbar-validate',
                hint: chrome.hintValidate,
                onTap: controller.canValidate ? widget.onValidate : null,
              ),
              // VISUAL row 1: the one action that saves is the one
              // action that stands out.
              _ToolbarButton(
                label: applyLabel,
                keyName: 'toolbar-apply',
                hint: chrome.hintApply,
                emphasis: _ToolbarEmphasis.primary,
                onTap: dirty && controller.canWrite ? widget.onApply : null,
              ),
              // ... and the one action that throws work away is
              // deliberately quieter, never a second thing that
              // looks like the default.
              _ToolbarButton(
                label: chrome.actionDiscard,
                keyName: 'toolbar-revert',
                hint: chrome.hintRevert,
                emphasis: _ToolbarEmphasis.secondary,
                onTap: dirty ? controller.revert : null,
              ),
              _ToolbarButton(
                label: chrome.sectionDocumentTools,
                keyName: 'toolbar-document',
                hint: chrome.hintDocumentTools,
                onTap: _toggleDocumentTools,
              ),
              _ToolbarButton(
                label: chrome.actionOperations,
                keyName: 'toolbar-operations',
                hint: chrome.hintOperations,
                onTap: widget.onOperationsToggle,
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
          if (widget.operationsExpanded)
            _OperationsMenu(
              onDoctor: widget.onDoctor,
              onExport: widget.onExport,
              onImport: widget.onImport,
              onLkg: widget.onLkg,
              onOperationsToggle: widget.onOperationsToggle,
            ),
          // The document tools: the two read commands that no
          // longer share the top level
          // (`proposal_1.md` VISUAL row 1). Same inline-list
          // shape as the operations overflow, its own open bit, and
          // the SAME entry keys (`toolbar-source`,
          // `toolbar-reload`) so a test or a host that addresses
          // those commands by key addresses the same buttons.
          if (_documentToolsExpanded)
            _DocumentToolsMenu(
              onSourceToggle: widget.onSourceToggle,
              onReload: widget.onReload,
              onClose: _closeDocumentTools,
            ),
        ],
      ),
    );
  }
}

/// How much visual weight a top-level toolbar command carries
/// (`proposal_1.md` VISUAL row 1: one primary action, one secondary,
/// the rest plain). Every value is painted from theme
/// roles that already exist — no new palette color,
/// no Material leaf control (amendments 17, 47 and 48.1).
enum _ToolbarEmphasis {
  /// The one action that saves the user's work: the accent as both
  /// the outline and the label, at the heaviest control weight.
  primary,

  /// An ordinary command — exactly what [_FlatButton]
  /// has always painted, which is why the row's
  /// unchanged members keep their look.
  neutral,

  /// A command whose effect is to throw something away:
  /// secondary text and the hairline outline, so it never
  /// competes with the primary action.
  secondary,
}

/// The top-level toolbar button: [_FlatButton]'s exact
/// widgets-layer shape (a bordered label, a hover cursor, a
/// `Semantics` node carrying the hint and the stable key,
/// `null` `onTap` = a greyed-out affordance that does nothing)
/// with one addition — the [emphasis] the
/// `proposal_1.md` VISUAL row 1 asks for.
///
/// This is deliberately a sibling of [_FlatButton] rather than a new
/// parameter on it: [_FlatButton] is the whole library's
/// button and lives in `editor_rows.dart`, and the
/// emphasis is a TOOLBAR concern — every other
/// surface of the editor keeps its current quiet
/// buttons, which is what makes the primary action readable as the
/// one emphasized thing on the screen.
///
/// KEYBOARD (tester-B finding `TB-F1`): VISUAL row 1b moved
/// the command run onto this button and silently lost the
/// row-2b keyboard path every other control keeps. `SPEC.md` §20
/// ("usable with mouse, KEYBOARD and touch") and row 1's acceptance
/// ("…then apply or discard") are about THIS surface, so the command
/// carries exactly the treatment `_TapArea`/[_FlatButton] carry: an
/// ENABLED command owns a `FocusNode`, is a member of the default
/// traversal, fires `onTap` on `Enter`/`Space` through [_activateOnKey],
/// and wears the `paint.accent` ring while focused — no new palette
/// token. A DISABLED command asks for no focus at all, so the
/// keyboard can never land on a command with no callback (the same
/// rule `editor_rows.dart:1571` gives [_FlatButton]).
class _ToolbarButton extends StatefulWidget {
  const _ToolbarButton({
    required this.label,
    required this.keyName,
    required this.onTap,
    this.hint,
    this.emphasis = _ToolbarEmphasis.neutral,
  });

  final String label;
  final String keyName;
  final VoidCallback? onTap;
  final String? hint;

  /// The visual weight; `neutral` is the default so a command that
  /// says nothing about emphasis is exactly the button it
  /// was before.
  final _ToolbarEmphasis emphasis;

  @override
  State<_ToolbarButton> createState() => _ToolbarButtonState();
}

class _ToolbarButtonState extends State<_ToolbarButton> {
  /// The command's OWN focus node, exactly as [_TapArea] and
  /// [_FlatButton] own one: the ring follows it and it is
  /// disposed with the command.
  late final FocusNode _focusNode;

  /// Whether [_focusNode] (or a descendant) holds the focus right
  /// now — the only thing that makes the ring get painted.
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    _focusNode = FocusNode(debugLabel: widget.keyName);
  }

  @override
  void didUpdateWidget(_ToolbarButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.keyName != widget.keyName) {
      _focusNode.debugLabel = widget.keyName;
    }
  }

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final paint = AisetPaint.of(context);
    final onTap = widget.onTap;
    final enabled = onTap != null;
    // A disabled command is never a focus candidate
    // (`canRequestFocus: false` below), so it never reaches the
    // ring branch; guarding anyway keeps the paint rule honest
    // for a mid-frame enable/disable.
    final ringShown = enabled && _focused;
    // The three levels differ ONLY in which existing theme roles
    // outline the box and set the label, plus the label weight.
    // Disabled always wins, so an emphasized action never
    // looks MORE available when it is not (HUI-09: the enabled
    // state is a render hint and this hint is the same hint
    // `_FlatButton` gives). The focus ring then overrides the
    // emphasis outline: the SAME `paint.accent` at the
    // SAME 2 px [_kAisetFocusRingWidth] the row controls use,
    // which is what makes a focused command locatable by a keyboard
    // user without inventing a token.
    final outline = !enabled
        ? paint.disabledText
        : ringShown
            ? paint.accent
            : switch (widget.emphasis) {
                _ToolbarEmphasis.primary => paint.accent,
                _ToolbarEmphasis.neutral => paint.border,
                _ToolbarEmphasis.secondary => paint.border,
              };
    final labelColor = !enabled
        ? paint.disabledText
        : switch (widget.emphasis) {
            _ToolbarEmphasis.primary => paint.accent,
            _ToolbarEmphasis.neutral => paint.primaryText,
            _ToolbarEmphasis.secondary => paint.secondaryText,
          };
    // `null` means "say nothing about the weight" — what
    // `_FlatButton` has always done — so a neutral command
    // merges the identical style it merged before.
    final labelWeight = widget.emphasis == _ToolbarEmphasis.primary
        ? FontWeight.w700
        : null;
    // The primary action's emphasis border and the focus ring
    // are the SAME width, so the ring never moves
    // a pixel of the geometry the UI1 paint barrier measures.
    final outlineWidth =
        (widget.emphasis == _ToolbarEmphasis.primary && enabled) || ringShown
            ? _kAisetFocusRingWidth
            : 1.0;
    final button = DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: outline, width: outlineWidth),
        borderRadius: BorderRadius.circular(paint.radii.button),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
            horizontal: paint.spacing.buttonGap,
            vertical: paint.spacing.fieldVertical),
        child: Text(
          widget.label,
          style: paint.typography.control.merge(TextStyle(
              color: labelColor, fontWeight: labelWeight)),
        ),
      ),
    );
    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      child: Focus(
        focusNode: _focusNode,
        // A command with no callback is not a tab stop at all,
        // the same rule [_FlatButton] gives at
        // `editor_rows.dart:1571`.
        canRequestFocus: enabled,
        onFocusChange: (hasFocus) {
          if (!mounted) return;
          // The focus change is only a paint change: a rebuild
          // must not fire a callback the user did not ask for.
          setState(() => _focused = hasFocus);
        },
        onKeyEvent: (node, event) => _activateOnKey(node, event, onTap),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Semantics(
            key: ValueKey<String>(widget.keyName),
            button: true,
            enabled: enabled,
            label: widget.hint ?? widget.label,
            child: button,
          ),
        ),
      ),
    );
  }
}

/// The inline `toolbar-document` command list
/// (`proposal_1.md` VISUAL row 1, "put source/reload with document
/// tools"): the two read commands of `SPEC.md`
/// amendment 14 that a routine edit does not
/// need — the read-only raw source view and the reread.
///
/// Both entries are ALWAYS enabled: neither is a write, neither
/// needs a host seam, and the service answers for a principal that
/// may not use one (HUI-09 — the chrome grants nothing). The
/// heading is the SAME resource as the overflow
/// button's label, so the open list is unmistakably the
/// button the user just pressed.
class _DocumentToolsMenu extends StatelessWidget {
  const _DocumentToolsMenu({
    required this.onSourceToggle,
    required this.onReload,
    required this.onClose,
  });

  /// Opens/closes the read-only raw source panel (slice 4d).
  final VoidCallback onSourceToggle;

  /// Rereads the document through the controller.
  final VoidCallback onReload;

  /// Closes the list itself — an enabled entry selects a command,
  /// so the list must not stay open under the panel it just
  /// opened (§D0, the operations list's rule).
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final chrome = chromeOf(context);
    final paint = AisetPaint.of(context);
    // Source then Reload: the command that SHOWS
    // the document comes before the one that DISCARDS the visible
    // view by rereading it.
    final entries = <_OperationEntry>[
      (
        label: chrome.actionShowSource,
        keyName: 'toolbar-source',
        hint: chrome.hintSourceToggle,
        onTap: () {
          onClose();
          onSourceToggle();
        },
      ),
      (
        label: chrome.actionReload,
        keyName: 'toolbar-reload',
        hint: chrome.hintReload,
        onTap: () {
          onClose();
          onReload();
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
            key: const ValueKey<String>('document-menu'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                chrome.sectionDocumentTools,
                key: const ValueKey<String>('document-menu-title'),
                // A section header is PRIMARY text of its
                // section, exactly the draft-panel title's rule (S4f).
                style: paint.typography.sectionHeader
                    .merge(TextStyle(color: paint.primaryText)),
              ),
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
          // `Wrap`, not `Row`: a `Row` hands its children an
          // UNBOUNDED main-axis constraint, so the
          // header text could never shrink to the width the panel has
          // and took its natural single-line width. Measured:
          // the header line overflowed a 360 px form by 74 px at
          // 1× and by 1244 px at 4× once a draft existed (the
          // horizontal sibling of review findings UI1-01/UI1-02,
          // and pre-existing: the same numbers measure on `85a4ead`).
          // A wrapped run is the overflow-safe shape the toolbar
          // command run, the search bar and the search results
          // header use. Same children, same order, same keys.
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: paint.spacing.controlGap,
            runSpacing: paint.spacing.formGap,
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
