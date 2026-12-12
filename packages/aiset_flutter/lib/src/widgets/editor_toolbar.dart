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

/// The header bar (`proposal_ui_update1.md` §7 and §15's ui-3 ruling):
/// the SIX equal-width primary controls `Validate · Apply changes (N) ·
/// Discard · Reload · Details · Tools…`, the two quick view-command
/// squares of §15 ([_QuickViewCommands]), plus the dirty indicator.
///
///  * `toolbar-validate`, `toolbar-apply` (PRIMARY, "Apply changes (N)",
///    N being the staged-operation count), `toolbar-revert` (SECONDARY,
///    "Discard"), `toolbar-reload` and `toolbar-tools` are the commands;
///  * `details-technical-toggle` is the global technical-details
///    disclosure, moved out of the tree body into this row by §7 while
///    keeping its key and its `Semantics` shape;
///  * `toolbar-tools` is the ONE overflow: its popup is installed by
///    the §2 adaptive seam (`AisetChrome.presentMenu`), so it
///    FLOATS and never pushes the tree down. The two inline overflow
///    buttons this file used to ship (`toolbar-document`,
///    `toolbar-operations`) are retired with that defect. The popup holds
///    §7's five commands PLUS §15's four view commands
///    (`view-expand-all`, `view-collapse-all`, `view-show-absent`,
///    `view-values-as-text`), all always enabled;
///  * `toolbar-expand-all` / `toolbar-collapse-all` are the two small
///    SQUARE GLYPH buttons that duplicate the first pair of those four on
///    their own line under the run (§15's one-tap access). They carry
///    NO visible word: `SPEC_.md`'s §40 amendment allows an
///    icon-only quick button ONLY where the label is reachable
///    through the tooltip and is published to accessibility, and
///    both duties are met by the SAME `hintExpandAll`/`hintCollapseAll`
///    resource the menu entry hints with (one resource, three
///    surfaces — see [_QuickCommand]).
///
/// EQUAL WIDTH (§7): every one of the six controls is laid out at
/// the same width, measured from the widest label of the group — the
/// emphasis is therefore CARRIED BY COLOR ALONE and never by size. See
/// [_ToolbarRow] for the measurement and the wrap.
///
/// `proposal_1.md` VISUAL row 1 is what still orders and WEIGHTS
/// this row: the routine decisions — check the draft, apply it, throw it
/// away — sit on the top level. Emphasis is carried by the theme's own
/// tokens (see [_ToolbarEmphasis]): no new palette color, no Material leaf
/// control (amendments 17 and 47), no icon-only affordance.
///
/// TODO(l10n-hints): stage-5 acceptance for amendments
/// 40/44 — every control this file
/// owns (the six toolbar controls, the dirty chip, the draft-panel
/// toggle/clear/per-row remove, the banner's two actions)
/// gets a hover/long-press `Tooltip` (Overlay-based, arriving
/// with ui-r2c) whose text is the SAME localized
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
///  * Details — always (a pure view toggle);
///  * Tools… — always (it opens a list, it runs no command itself);
///  * the Source entry — always (a read command; the view grants
///    nothing the principal's permissions do not already give);
///  * the four §15 view commands and both quick squares —
///    ALWAYS, on a clean or a dirty document alike: they change how the
///    document is SHOWN and write nothing, so there is no permission for
///    the chrome to gate (HUI-09) and no host seam that could be
///    missing. This is deliberately NOT the same rule as the §8 raw-source
///    EDIT path, which stays guarded while a draft is staged.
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
    required this.detailsExpanded,
    required this.onDetailsToggle,
    required this.toolsExpanded,
    required this.onToolsToggle,
    required this.onToolsClose,
    required this.onDoctor,
    required this.onExport,
    required this.onImport,
    required this.onLkg,
  });

  final AisetEditorController controller;

  /// The command hooks, injected so the widget stays a pure
  /// presentation of controller state (the editor state owns the
  /// busy flag and the outcome chip). Each hook fires its async
  /// controller command and returns.
  final VoidCallback onApply;
  final VoidCallback onValidate;
  final VoidCallback onReload;

  /// Opens/closes the raw source panel (slice 4d, `SPEC.md`
  /// amendment 14). Since `proposal_ui_update1.md` §7 it is an entry of
  /// the `toolbar-tools` menu rather than a top-level command; its own
  /// behavior is unchanged.
  ///
  /// Always enabled: the view grants nothing the
  /// principal's permissions do not already give (the
  /// controller answers `null` for a source the
  /// projection withholds, and the panel renders the honest
  /// "not available" note instead of a value).
  final VoidCallback onSourceToggle;

  /// Whether the global technical-details disclosure is open, and the
  /// hook that flips it (§7 moved the disclosure out of the tree body
  /// into this row). The STATE stays where it was — the editor
  /// `State`, like every other view toggle — so a reload or a
  /// controller swap cannot leave an orphaned disclosure flag, and
  /// the control keeps its shipped `details-technical-toggle` key.
  final bool detailsExpanded;
  final VoidCallback onDetailsToggle;

  /// Whether the `toolbar-tools` menu is open, plus its two hooks: the
  /// toggle (the `Tools…` button itself) and the close (an entry
  /// selection, and the seam's own `onClose`).
  ///
  /// The open bit is EDITOR-owned, exactly as the retired
  /// `toolbar-operations` list's was (slice UI-1, §D0) and for the same
  /// reason: the editor's lifecycle hooks — a reload, a controller swap,
  /// and, in the inline fallback only, a tap on the tree body —
  /// reset the view's transient state from one place. The toolbar keeps
  /// only the anchor `GlobalKey` the seam needs to place the surface.
  final bool toolsExpanded;
  final VoidCallback onToolsToggle;
  final VoidCallback onToolsClose;

  /// Opens/closes the read-only Doctor diagnosis panel (slice UI-2a,
  /// `SPEC.md` amendment 14, §D3). NULLABLE so a host or a
  /// test that constructs the toolbar without the Doctor seam still
  /// compiles; `null` keeps the entry DISABLED — §D0's rule that an
  /// unwired command is a disabled command, never a fake one.
  final VoidCallback? onDoctor;

  /// Opens/closes the Export panel (slice UI-3, §D2). NULLABLE for the
  /// same §D0 reason: with no host sink seam the owner passes `null`
  /// and the entry stays disabled.
  final VoidCallback? onExport;

  /// Opens/closes the Import panel (slice UI-4a, §D1). NULLABLE for the
  /// same §D0 reason: with no host reader seam the owner passes
  /// `null` and the entry stays disabled with the `hintImportDisabled`
  /// hint, so the UI-1 pins keep holding.
  final VoidCallback? onImport;

  /// Opens/closes the Last-known-good panel (slice UI-5, §D4). NULLABLE
  /// for the same §D0 reason. `AisetEditor` passes it
  /// UNCONDITIONALLY because the command needs no host seam (a live
  /// read-only query); `null` here only serves a host or test that
  /// constructs the toolbar without the command at all.
  final VoidCallback? onLkg;

  @override
  State<_DraftToolbar> createState() => _DraftToolbarState();
}

/// The state of the toolbar: the ONE open/closed bit of the
/// `toolbar-tools` menu.
///
/// The one piece of state it owns is the anchor `GlobalKey`: the open bit
/// itself is the EDITOR's, so the §D0 lifecycle hooks keep closing the menu
/// from the place they closed the retired overflow from
/// (`_toolsExpanded` in `aiset_editor.dart`).
class _DraftToolbarState extends State<_DraftToolbar> {
  /// The seam's anchor: the `Tools…` button's own element, so the menu
  /// surface is placed directly under it.
  ///
  /// It MUST be a `GlobalKey`: the presentation the seam installs is a
  /// SIBLING of the button (it lives in the editor's theatre, or on the
  /// host's route stack, ABOVE the toolbar's own subtree) and a plain
  /// `Key` has no public route to its element. A `GlobalKey` inside
  /// this `Wrap` child list is safe: the list holds exactly one such
  /// widget, and the button is never re-parented while the
  /// menu is open.
  final GlobalKey _toolsAnchor = GlobalKey(debugLabel: 'toolbar-tools');

  /// The staged-operation count the primary action renders.
  int get _stagedCount => widget.controller.stagedOperations.length;

  /// Whether the menu is open: the owner's bit, read here.
  bool get _toolsExpanded => widget.toolsExpanded;

  /// Selecting an entry closes the menu and THEN runs its command, in
  /// that order (§D0's rule, carried over verbatim from the retired
  /// overflow): the panel the entry opens is a body-slot sibling of the
  /// toolbar, so a menu left hanging over it would be stale chrome. The
  /// editor owns the bit, so this only asks it to clear.
  void _selectToolsEntry(VoidCallback action) {
    widget.onToolsClose();
    action();
  }

  /// The `toolbar-tools` entries: §7's five commands in §7's order —
  /// the raw source view, the two document transfers, then the two read-only
  /// diagnostics (Source · Export JSON5 · Import JSON5 · Doctor · Last known
  /// good) — followed by the FOUR view commands `proposal_ui_update1.md`
  /// §15's ui-3 ruling appends (Expand all · Collapse all · Show/Hide absent
  /// keys · Show values as text/fields). Reload is NOT one of them — §6/§7
  /// made it a primary-row button, and it is a different operation from Discard.
  ///
  /// The order of the appended four is the ruling's own list, not a
  /// convenience: the menu is the ONLY place the two toggle commands
  /// exist, and the two commands that also have a quick button are
  /// listed first so a reader who opens the menu sees the duplicate pair
  /// together.
  ///
  /// The entry KEYS are the ones slices 4d/UI-2a/UI-3/UI-4a/UI-5
  /// shipped with, so a test or a host that addresses a command by key
  /// addresses the SAME affordance; only how it is reached moved. The four
  /// ui-3 keys are new (`view-expand-all`, `view-collapse-all`,
  /// `view-show-absent`, `view-values-as-text`) and stable for the same
  /// reason (§15: a menu entry is addressed by name, never by position).
  ///
  /// A `null` `onTap` is the seam's own disabled-entry shape
  /// (§D0): the row stays PRESENT but greyed and inert, never
  /// hidden and never faked, and its hint names the missing seam.
  ///
  /// WHY THE FOUR VIEW COMMANDS READ THE CONTROLLER DIRECTLY. The two state
  /// flags they paint their labels from (`showAbsent`, `valuesAsText`)
  /// are CONTROLLER view state, not editor-widget state, so they are the
  /// `toolbar-revert`/`controller.revert` case of this file rather than the
  /// `detailsExpanded` case: `detailsExpanded` is a prop because its SOURCE is
  /// the editor's own `State` (the disclosure is widget state by §7's design),
  /// while reading the flag off [controller] here keeps ONE copy of the
  /// truth — the same object `bindings.dart`'s `_buildTreeModel` and
  /// `editor_rows.dart`'s value column already consume, so a label can
  /// never disagree with what the tree renders. The repaint path is the
  /// shipped one: every setter calls `_notify()`, the editor's
  /// `_onControllerChanged` answers it with `setState(() {})`, and the toolbar is
  /// rebuilt inside that build (the same chain `toolbar-dirty` rides).
  List<AisetChromeMenuItem> _toolsItems(AppLocalizations chrome) {
    // An enabled entry closes the menu and runs its command, in that
    // order (§D0). A `null` action stays `null`, which is the seam's own
    // disabled-entry shape: the row is present, greyed and inert, and its
    // hint names exactly the missing seam.
    AisetChromeMenuItem entry(
      String keyName,
      String label,
      String hint,
      VoidCallback? action,
    ) =>
        AisetChromeMenuItem(
          keyName: keyName,
          label: label,
          hint: hint,
          onTap: action == null ? null : () => _selectToolsEntry(action),
        );
    final controller = widget.controller;
    return <AisetChromeMenuItem>[
        entry(
          'toolbar-source',
          chrome.actionShowSource,
          // Always enabled: a read command with no host seam
          // (HUI-09 — the chrome grants nothing).
          chrome.hintSourceToggle,
          widget.onSourceToggle,
        ),
        entry(
          'operations-export',
          chrome.actionExport,
          widget.onExport == null
              ? chrome.hintExportDisabled
              : chrome.hintExport,
          widget.onExport,
        ),
        entry(
          'operations-import',
          chrome.actionImport,
          widget.onImport == null
              ? chrome.hintImportDisabled
              : chrome.hintImport,
          widget.onImport,
        ),
        entry(
          'operations-doctor',
          chrome.actionDoctor,
          widget.onDoctor == null
              ? chrome.hintDoctorDisabled
              : chrome.hintDoctor,
          widget.onDoctor,
        ),
        entry(
          'operations-lkg',
          chrome.actionLkg,
          // §D4: LKG has NO host seam (a live read-only query), so
          // unlike Import/Export its enablement never depends on one. A
          // principal without `settings_load_lkg` STILL gets the
          // enabled entry: `loadLkg` THROWS `FORBIDDEN` and the panel
          // renders it (§D0, exactly the Doctor entry's posture).
          widget.onLkg == null ? chrome.hintLkgDisabled : chrome.hintLkg,
          widget.onLkg,
        ),
        // -- the four ui-3 view commands (§15 ruling) --------------
        //
        // ALL FOUR ARE ALWAYS ENABLED, and by the same rule as the Source
        // entry above: they are pure VIEW commands that touch no stored
        // data, so there is no permission for the chrome to gate and
        // nothing for a host seam to be missing (HUI-09 — a render hint
        // never grants or withholds a write). That is also why they
        // work on a DIRTY draft: unlike the raw-`Source` EDIT path, which
        // §8 refuses while a draft is staged, none of these four reads or
        // writes the document.
        //
        // Expand/Collapse call the controller's COMMANDS (they set the
        // mutually exclusive `allExpanded`/`allCollapsed` hints), so they
        // have no flip label: the words name what the NEXT
        // press does to the whole tree, and the tree's own per-row
        // `+`/`−` toggles stay the way to reopen one container.
        entry(
          'view-expand-all',
          chrome.actionExpandAll,
          chrome.hintExpandAll,
          // THE SAME COMMAND the quick button below drives, so
          // the duplicate pair cannot diverge in state (§15).
          controller.expandAll,
        ),
        entry(
          'view-collapse-all',
          chrome.actionCollapseAll,
          chrome.hintCollapseAll,
          controller.collapseAll,
        ),
        // The two state toggles use the shipped `detailsTechnicalShow`/
        // `detailsTechnicalHide` precedent: a label FLIP over ONE persistent
        // hint resource, because the seam's `AisetChromeMenuItem`
        // carries no checked state (§15: no new seam capability, no
        // protected-spec change). The hint stays the same in both
        // states for the same reason the disclosure's does — it explains
        // the VIEW, the label names the next press.
        entry(
          'view-show-absent',
          controller.showAbsent
              ? chrome.actionHideAbsent
              : chrome.actionShowAbsent,
          chrome.hintShowAbsent,
          () => controller.showAbsent = !controller.showAbsent,
        ),
        entry(
          'view-values-as-text',
          controller.valuesAsText
              ? chrome.actionValuesAsTree
              : chrome.actionValuesAsText,
          chrome.hintValuesAsText,
          () => controller.valuesAsText = !controller.valuesAsText,
        ),
    ];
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
    // The six controls of §7's primary row, in display order. EVERY
    // entry of this list joins the equal-width measurement, so a new
    // primary control is added HERE and not beside it.
    final controls = <_ToolbarCommand>[
      _ToolbarCommand(
        keyName: 'toolbar-validate',
        label: chrome.actionValidate,
        hint: chrome.hintValidate,
        onTap: controller.canValidate ? widget.onValidate : null,
      ),
      // VISUAL row 1: the one action that saves is the one that
      // stands out — and since §7 every control is the same
      // size, so that emphasis is carried by COLOR alone.
      _ToolbarCommand(
        keyName: 'toolbar-apply',
        label: applyLabel,
        hint: chrome.hintApply,
        emphasis: _ToolbarEmphasis.primary,
        onTap: dirty && controller.canWrite ? widget.onApply : null,
      ),
      // ... and the one action that throws work away is
      // deliberately quieter, never a second thing that
      // looks like the default.
      _ToolbarCommand(
        keyName: 'toolbar-revert',
        label: chrome.actionDiscard,
        hint: chrome.hintRevert,
        emphasis: _ToolbarEmphasis.secondary,
        onTap: dirty ? controller.revert : null,
      ),
      _ToolbarCommand(
        keyName: 'toolbar-reload',
        label: chrome.actionReload,
        hint: chrome.hintReload,
        // A read command, always available (§6: Reload is not
        // Discard — it re-reads storage and never drops the draft).
        onTap: widget.onReload,
      ),
      // §7: the global technical-details disclosure is a control of THIS
      // row now, not a line of the tree body. Its keys
      // (`details-technical-toggle` on the control,
      // `details-technical-toggle-label` on its `Text`) and its
      // amendment-40 hint are the shipped ones, so the disclosure's
      // behavioral, keyboard and theme tests address the same
      // affordance in its new place.
      _ToolbarCommand(
        keyName: 'details-technical-toggle',
        labelKey: 'details-technical-toggle-label',
        label: widget.detailsExpanded
            ? chrome.detailsTechnicalHide
            : chrome.detailsTechnicalShow,
        hint: chrome.hintTechnicalDetails,
        onTap: widget.onDetailsToggle,
      ),
      // The ONE overflow, LAST so the routine command run keeps its
      // placement when the row wraps (§7).
      _ToolbarCommand(
        keyName: 'toolbar-tools',
        label: chrome.actionOperations,
        hint: chrome.hintOperations,
        onTap: widget.onToolsToggle,
      ),
    ];
    return Padding(
      padding: EdgeInsets.symmetric(
          horizontal: paint.spacing.edge, vertical: paint.spacing.rowGap),
      // The toolbar is a body-slot child of the editor's own
      // chrome; it takes exactly the height of the command run
      // (plus the quick-command row, the disclosure caption and the dirty
      // chip's line). The menu is NOT a row of
      // this Column in the floating modes — see below.
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _ToolbarRow(
            controls: controls,
            // The `Tools` control carries the seam's anchor `GlobalKey`
            // so the menu surface is placed directly under it. Only that
            // one control gets one: a `GlobalKey` must be
            // unique in the tree, and the row rebuilds its
            // controls in place, so the key survives a re-measure of the
            // shared width and a `Details` label flip.
            anchorFor: (String keyName) =>
                keyName == 'toolbar-tools' ? _toolsAnchor : null,
          ),
          // The `Tools…` menu, asked for from the OWNER's
          // build (§2's declarative seam). The returned widget is the
          // presentation itself: a zero-size mount point in the two
          // floating modes, so opening the menu costs the
          // layout NOTHING and the tree below the toolbar
          // never moves — which is the whole point of §7 and the
          // defect the two inline overflow buttons had. In the
          // inline fallback (§2 path 3) it is the in-flow
          // list, i.e. the shape a bare host had before.
          //
          // It stays IMMEDIATELY under `_ToolbarRow`, exactly where ui-r2b
          // put it: in the one mode where the presentation is in
          // flow the list then still reads as the run's own
          // overflow, and the quick pair below it is
          // the run's second line (measured: both real
          // paths inside the editor are FLOATING —
          // `overlayFloat` for a bare host, `hostDialog`
          // under Material chrome — so the mount contributes 0 px
          // and the pair sits directly under the six
          // on every surface a user actually gets).
          AisetChrome.presentMenu(
            context,
            keyName: 'toolbar-tools',
            items: _toolsItems(chrome),
            visible: _toolsExpanded,
            anchor: _toolsAnchor,
            onClose: widget.onToolsClose,
          ),
          // §15's ui-3 ruling: the two view commands the user asked to reach
          // in ONE tap are duplicated HERE, on their own line, and they
          // deliberately do NOT join `_ToolbarRow`'s measured `controls` list
          // (see [_QuickViewCommands] for the equal-width contract that
          // placement protects). This is the ONLY line of chrome the
          // pair costs, and the 63-cell reserve re-measurement in the round
          // ledger is what licenses that cost.
          _QuickViewCommands(
            onExpandAll: controller.expandAll,
            onCollapseAll: controller.collapseAll,
          ),
          // The disclosure's contract sentence, VISIBLE directly under the
          // control that also publishes it to semantics — the retired
          // `_TechnicalDetailsToggle` widget's own rule, kept verbatim: a
          // reader learns BEFORE opening the details that keys and types
          // appear while security, read-only, pending and error states
          // never hide. It travels with the control into this row
          // because §7 moved the control, and a caption orphaned at the top
          // of the tree would explain nothing any more. The ONE ARB
          // resource is reused; no new string, so the parity gate is
          // untouched.
          Padding(
            padding: EdgeInsets.only(top: paint.spacing.micro),
            child: Text(
              chrome.hintTechnicalDetails,
              key: const ValueKey<String>('details-technical-hint'),
              style: paint.typography.caption
                  .merge(TextStyle(color: paint.secondaryText)),
            ),
          ),
          if (dirty)
            Align(
              // The indicator is NOT one of the six equal-width
              // controls (it is state, not a command), so it keeps its own
              // quiet line under the run rather than joining the
              // measurement. `Align` + start is the
              // retired `Wrap` child's own resting place.
              alignment: AlignmentDirectional.centerStart,
              child: Padding(
                padding: EdgeInsets.only(top: paint.spacing.rowGap),
                child: _ChipBox(
                  label: chrome.toolbarDirty,
                  foreground: paint.error,
                  keyName: 'toolbar-dirty',
                  hint: chrome.hintToolbarDirty,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// One primary-row command: its stable key, its visible label, its
/// semantics hint, its emphasis, and its action (`null` = disabled,
/// §D0).
///
/// Grouping them keeps "the equal-width measurement, the rendered button and
/// the focus order all see the SAME control" one decision instead of
/// three that can drift.
class _ToolbarCommand {
  const _ToolbarCommand({
    required this.keyName,
    required this.label,
    required this.onTap,
    this.hint,
    this.labelKey,
    this.emphasis = _ToolbarEmphasis.neutral,
  });

  final String keyName;

  /// The visible label — the ARB `action*`/`details*` resource the toolbar
  /// resolved (amendment 40: no user-facing literal lives in library
  /// code). This is also the input to the shared-width measurement.
  final String label;

  /// The action, or `null` for a disabled command (§D0).
  final VoidCallback? onTap;

  /// The semantics hint; `null` uses [label].
  final String? hint;

  /// The visual weight; `neutral` is an ordinary command.
  final _ToolbarEmphasis emphasis;

  /// The stable key to put on the label's `Text`, or `null` for a control
  /// whose label no test addresses by key.
  ///
  /// It exists for ONE control today: §7 moved the technical-details
  /// disclosure into this row, and its shipped label key
  /// `details-technical-toggle-label` (the `Text` under
  /// `details-technical-toggle`) has to survive the move so the
  /// disclosure's behavioral, keyboard and theme tests keep addressing the
  /// exact widget they addressed before.
  final String? labelKey;
}

/// The primary command row of `proposal_ui_update1.md` §7: the six
/// controls at ONE shared width, right-biased when they wrap.
///
/// WHY A MEASURED WIDTH AND NOT A LAYOUT TRICK. §7 wants every control
/// exactly as wide as the widest label of the group. Two shapes were
/// available and one is provably wrong here:
///
///  * `IntrinsicWidth` cannot do it for THIS row at all: a
///    `RenderIntrinsicWidth` measures and then lays its single child out
///    with a TIGHT width, so that child can never wrap — and the
///    compact-width fallback the user chose (2026-12-09) IS "wrap to a
///    second line with a right bias". It would also pay a second layout
///    pass over every descendant on every build.
///  * the pattern this package already ships for the same problem
///    (`_AisetRowGrid.measureSharedNameColumn` in `editor_rows.dart`)
///    measures the group ONCE per build with a `TextPainter` and shares
///    the answer down the tree through an `InheritedWidget`. That is what
///    this widget does, so the row wraps freely AND every control in
///    every run gets the same width.
///
/// The measurement is the widest single-line label at the style
/// that control really paints (the primary action is bolder, and bold is
/// wider) plus `2 * buttonGap + 2` for the button's own horizontal padding and
/// its 1 px border on each side. It reaches the buttons as a FLOOR through
/// `ConstrainedBox(minWidth)`, never a cap, so a label the measurement
/// somehow under-states still lays out at its natural width: the failure mode
/// is "one button came out wider", never a clipped or overflowing command.
///
/// The row is a `Wrap` (spacing `controlGap`, run spacing `rowGap`, the
/// shipped gaps, unchanged) inside `Align(centerEnd)` with
/// `alignment: WrapAlignment.end` — the ui-r1c §4 mechanism restated for the
/// command run: a run that does not fit continues on a new line HUGGING the
/// right edge, and nothing crosses the form's inset on either side.
class _ToolbarRow extends StatelessWidget {
  const _ToolbarRow({required this.controls, this.anchorFor});

  /// The controls, in display order.
  final List<_ToolbarCommand> controls;

  /// The optional anchor `GlobalKey` of the control named [keyName], or
  /// `null` for a control that anchors nothing.
  ///
  /// The row cannot own the key: the anchor belongs to the `State` that
  /// asks the seam for the surface, and that is the
  /// toolbar's (see [_DraftToolbarState._toolsAnchor]).
  final Key? Function(String keyName)? anchorFor;

  /// The single-line intrinsic width of [text] at [style], or 0 for an
  /// empty label. The row grid's private helper does the same job for
  /// the name column; a separate library cannot reach it.
  static double _labelWidth(
    String text,
    TextStyle style,
    TextDirection direction,
    TextScaler scaler,
  ) {
    if (text.isEmpty) return 0;
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: direction,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  @override
  Widget build(BuildContext context) {
    final paint = AisetPaint.of(context);
    final direction = Directionality.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    var widest = 0.0;
    for (final control in controls) {
      final style = paint.typography.control.merge(TextStyle(
          fontWeight: control.emphasis == _ToolbarEmphasis.primary
              ? FontWeight.w700
              : null));
      final width = _labelWidth(control.label, style, direction, scaler);
      if (width > widest) widest = width;
    }
    // `ceilToDouble`: a `Text` breaks when its box is even a fraction of a
    // pixel narrower than its own intrinsic width, and this
    // measurement is a separate text layout from the button's own —
    // rounding the shared floor UP is what stops the widest label from
    // wrapping inside the box that was sized for it.
    final measured =
        widest.ceilToDouble() + 2 * paint.spacing.buttonGap + 2;
    // The cap: `LayoutBuilder` reads the width this row really wraps
    // at (the form's content box minus its own edge padding), so a
    // control is never wider than the row that holds it. Without the cap a
    // long label at a big text scalar would lay out ONE button
    // past the right edge — `Wrap` reports no overflow error for that, which
    // is exactly how the old row could stick out of the surface.
    // Clamping keeps the §7 equal-width law in the one case where the
    // measured floor cannot be honoured: all six
    // controls then share the CAP, which is still one width.
    return LayoutBuilder(
      builder: (context, constraints) => _ToolbarRowExtent(
        width: constraints.hasBoundedWidth && constraints.maxWidth < measured
            ? constraints.maxWidth
            : measured,
        child: Align(
          // `Align`, not a bare `Wrap`: the parent `Column` is
          // start-cross-aligned, so a shrink-wrapped `Wrap` collapses to
          // its widest run and `WrapAlignment.end` becomes
          // indistinguishable from `start` — the right bias would be a
          // comment instead of a geometry. `Align` fills the
          // incoming width and then places every run at its end.
          alignment: AlignmentDirectional.centerEnd,
          child: Wrap(
            spacing: paint.spacing.controlGap,
            runSpacing: paint.spacing.rowGap,
            alignment: WrapAlignment.end,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final control in controls)
                _ToolbarButton(
                  label: control.label,
                  keyName: control.keyName,
                  hint: control.hint,
                  emphasis: control.emphasis,
                  labelKey: control.labelKey,
                  anchor: anchorFor?.call(control.keyName),
                  onTap: control.onTap,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The per-build shared width of the primary command row, handed to the
/// controls below it: the same `InheritedWidget` role `_RowGridScope`
/// plays for the tree's name column.
///
/// A control reads it with `dependOnInheritedWidgetOfExactType`, so a
/// rebuild that changes the widest label (a staged count going 9 → 10, the
/// `Details` ⇄ `Hide details` flip, a text-scalar change) re-sizes every
/// control of the row together rather than leaving one behind.
class _ToolbarRowExtent extends InheritedWidget {
  const _ToolbarRowExtent({required this.width, required super.child});

  /// The width every control of the row is laid out at: the measured
  /// floor, never a cap.
  final double width;

  /// The shared width [context]'s command row uses, or `null` when the
  /// control is NOT inside one — a host or a test that paints a
  /// toolbar button on its own, which then keeps its natural size.
  static double? of(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<_ToolbarRowExtent>()
      ?.width;

  @override
  bool updateShouldNotify(_ToolbarRowExtent oldWidget) =>
      oldWidget.width != width;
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
    this.labelKey,
    this.anchor,
    this.emphasis = _ToolbarEmphasis.neutral,
  });

  final String label;
  final String keyName;
  final VoidCallback? onTap;
  final String? hint;

  /// The optional stable key on the label's `Text`; see
  /// [_ToolbarCommand.labelKey].
  final String? labelKey;

  /// The optional `GlobalKey` of this control's box, handed to
  /// `AisetChrome.presentMenu` as the menu's anchor.
  final Key? anchor;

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
        // `KeyedSubtree` and not a key on the `Text` itself: the shipped
        // disclosure carried `details-technical-toggle-label` on a widget
        // whose DESCENDANT is the `Text`, and every test that reads the
        // label goes through `find.descendant(matching: Text)`,
        // which a key directly on the `Text` would break.
        child: KeyedSubtree(
          key: widget.labelKey == null
              ? null
              : ValueKey<String>(widget.labelKey!),
          child: Text(
            widget.label,
            style: paint.typography.control.merge(TextStyle(
                color: labelColor, fontWeight: labelWeight)),
          ),
        ),
      ),
    );
    // §7's equal width: the measured floor of the whole command row, read
    // from the row's own `InheritedWidget`. INSIDE the
    // `Semantics` node on purpose: the keyed box a test or a host
    // measures IS the one this constrains, so "all six controls are
    // the same width" is a statement about the surfaces the keys
    // actually address. A FLOOR, never a tight width — a
    // control whose label the measurement under-states takes its own
    // width instead of clipping (see [_ToolbarRow]).
    final shared = _ToolbarRowExtent.of(context);
    final boxed = shared == null
        ? button
        : ConstrainedBox(
            constraints: BoxConstraints(minWidth: shared), child: button);
    return AisetChromeTip.attach(
      context,
      // `hint ?? label`, i.e. the very expression the `Semantics` node
      // inside this subtree publishes (see the note on [_FlatButton]
      // in `editor_rows.dart` for why the fallback is the
      // rule rather than an omission).
      tip: widget.hint ?? widget.label,
      debugName: widget.keyName,
      child: MouseRegion(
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
          child: KeyedSubtree(
            // The seam's anchor has to sit on a LAID-OUT box
            // (`AisetChrome.presentMenu`'s doc), and `Semantics` owns
            // no render object, so the key goes on the wrapping
            // `KeyedSubtree` while the stable VALUE key stays on the
            // `Semantics` node exactly where every shipped
            // test reads it.
            key: widget.anchor,
            child: Semantics(
              key: ValueKey<String>(widget.keyName),
              button: true,
              enabled: enabled,
              label: widget.hint ?? widget.label,
              child: boxed,
            ),
          ),
        ),
      ),
      ),
    );
  }
}

// -- the ui-3 quick view commands -------------------------------------------

/// The side of a quick command's painted square, from the
/// theme's own density tokens.
///
/// `spacing.toggleSlot − spacing.glyphGap` — the
/// EXACT arithmetic `editor_rows.dart`'s §6 round
/// expand/collapse button applies to its circle
/// (`diameter: paint.spacing.toggleSlot - paint.spacing.glyphGap`), so the
/// library has ONE notion of "the small command glyph box" and a
/// host that re-scales `AisetSpacing` re-scales this control with
/// it. No new spacing token (§15 rules out `spacing.toggleSlot`
/// surgery, and a token invented for one control is a theme
/// surface change this round has no mandate for).
///
/// The shipped scale gives 26 − 10 = 16 px: the glyph stays the
/// same size as the row `+`/`−` it duplicates in
/// function, which is what makes the pair read as one family.
double _quickGlyphSide(AisetPaint paint) =>
    paint.spacing.toggleSlot - paint.spacing.glyphGap;

/// The quick Expand-all / Collapse-all pair of `proposal_ui_update1.md`
/// §15's ui-3 ruling: the two commands of the `Tools…` menu that the user
/// asked to ALSO have "as two small square buttons", for one-tap
/// access on a large tree.
///
/// WHY A ROW OF ITS OWN AND NOT A SEVENTH AND EIGHTH CONTROL. §7's
/// command run is ONE measured group: `_ToolbarRow`
/// takes the widest label of its `controls` list, hands that width to
/// every member through `_ToolbarRowExtent`, and
/// `editor_toolbar_tools_menu_test` TT-02/TT-03 + `editor_ui1_scaffold_test`
/// UI1-OVR-01 pin that the list is EXACTLY §7's six
/// controls and all six come out one width. A glyph-only
/// button has no label to measure, so joining the list would either
/// stretch the glyphs to 243 px (an absurd square) or change the
/// measured width of the six — the latter being exactly the silent contract
/// break this file's §7 note exists to prevent. The ruling's own
/// wording is "additionally DUPLICATED as two small square buttons in the
/// pinned toolbar chrome", which is a placement BESIDE
/// the run, and that is what this widget is: a right-biased `Row`
/// of two [_QuickCommand]s, keyed `toolbar-quick-commands`
/// so a geometry test can address the line itself.
///
/// ITS COST IN FLOW IS 45 px, AND THAT FIGURE IS
/// MEASURED, NOT ASSUMED: the two buttons are 44 px
/// in-flow hit boxes (`_MinHitTarget`, so the §40
/// amendment's condition 3 floor is real rather than merely painted)
/// plus the ONE `spacing.micro` (1 px) top offset the
/// disclosure's own caption line uses — deliberately NOT
/// `spacing.rowGap` (4 px), because this line belongs to
/// the run immediately above it, and because the reserve ladder this
/// chrome is budgeted against (`_kAisetChromeReserveRungs`) had only
/// 56 px of headroom in its tightest measured cell before the pair
/// existed (500 px at 1.0×). The ui-3 re-measurement of all 63
/// width x scalar cells is in the round ledger: the switching height is
/// unchanged in EVERY cell, no cell's reserve goes negative, and the
/// tightest headroom is now 11.1 px. ANY FUTURE ROUND THAT
/// ADDS A ROW TO THIS `Column` MUST RE-RUN THAT GRID: at
/// 11 px the next 45 px line is the one that moves a rung, and an
/// under-stated reserve is UI1-02's clipped `RenderFlex` overflow
/// coming back.
///
/// `Wrap`, not `Row`, so a wide glyph at an extreme text
/// scalar re-flows instead of crossing the form's edge — the same
/// reason §7's command run, the draft header and the status chips
/// are `Wrap`s.
///
/// The line is NOT conditional on the document state: the two commands are
/// read-only view commands (§15), so hiding them while a draft is
/// staged would be a gate they do not have.
class _QuickViewCommands extends StatelessWidget {
  const _QuickViewCommands({
    required this.onExpandAll,
    required this.onCollapseAll,
  });

  /// The two controller commands. NOT nullable and NOT
  /// permission-gated: `expandAll`/`collapseAll` are
  /// unconditional controller commands (they store UI state
  /// only), so an "unwired" §D0 shape would be a fake
  /// restriction here — unlike Export/Import, whose absence of a host
  /// seam is a real fact the menu entry must state.
  final VoidCallback onExpandAll;
  final VoidCallback onCollapseAll;

  @override
  Widget build(BuildContext context) {
    final chrome = chromeOf(context);
    final paint = AisetPaint.of(context);
    return Align(
      // RIGHT-BIASED, like §7's command run and §4's row-action chips:
      // these are secondary view commands, and the
      // left edge of the chrome is where the document's own
      // captions and rows start, so a start-aligned pair would
      // read as the first thing in the stack.
      alignment: AlignmentDirectional.centerEnd,
      child: Padding(
        padding: EdgeInsets.only(top: paint.spacing.micro),
        child: Wrap(
          key: const ValueKey<String>('toolbar-quick-commands'),
          spacing: paint.spacing.glyphGap,
          runSpacing: paint.spacing.controlGap,
          alignment: WrapAlignment.end,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _QuickCommand(
              keyName: 'toolbar-expand-all',
              // The §40 amendment's condition 1: the visible content
              // is ONLY the glyph, and the WORD lives in the
              // tooltip and the semantics label — both of
              // which are this SAME `hintExpandAll`
              // expression, the resource the menu entry's
              // hint uses too (one resource, three surfaces).
              glyph: chrome.glyphExpandAll,
              label: chrome.hintExpandAll,
              onTap: onExpandAll,
            ),
            _QuickCommand(
              keyName: 'toolbar-collapse-all',
              glyph: chrome.glyphCollapseAll,
              label: chrome.hintCollapseAll,
              onTap: onCollapseAll,
            ),
          ],
        ),
      ),
    );
  }
}

/// One square quick command: a [_QuickCommandSquare]
/// glyph inside the library's OWN focusable, keyboard-driven,
/// tooltip-bearing, ≥44-hit control class [_TapArea].
///
/// THIS IS THE "reuse beats re-implementation" HALF of the round.
/// `_TapArea` already ships every §20/§40 duty
/// the amendment's three conditions list: a `Focus` node with
/// `_activateOnKey` (ENTER and SPACE), `AisetChromeTip.attach`
/// (hover + long press, and it declines to install anything on a
/// theatre-less host rather than crashing — §17), `Semantics(button:
/// true, label: hint)`, and `_MinHitTarget`, which grows the
/// HIT box to [minHitTarget] IN FLOW rather than by overflowing an
/// ancestor. The ui-r1a rejection of the
/// OverflowBox/Stack underlay — `getSize` reports 44 while
/// margin taps fall through — is the documented reason
/// `_MinHitTarget` is the only acceptable mechanism, and reusing it is
/// what keeps that proof load-bearing here instead of re-litigating
/// it in a fifth button class.
///
/// [_FlatButton] and [_ToolbarButton] are the two candidates the brief
/// names, and both are the wrong SHAPE: each builds its own bordered label
/// `Text` from its own `label` field and
/// exposes no child slot, so routing a glyph through either one would mean
/// adding a widget parameter to a class used by the whole
/// library, or forking a fifth button — and `_ToolbarButton` is additionally the
/// row-measured sibling, which is the one thing this
/// placement rule forbids. `_TapArea` takes a `child` by design,
/// so it needs NO change: the square is the child.
class _QuickCommand extends StatelessWidget {
  const _QuickCommand({
    required this.keyName,
    required this.glyph,
    required this.label,
    required this.onTap,
  });

  /// The stable key of the control, and the `debugLabel` of the
  /// `Focus` node `_TapArea` owns for it.
  final String keyName;

  /// The ONLY visible content: `chrome.glyphExpandAll` /
  /// `glyphCollapseAll`, i.e. a localized TEXT glyph (⊞ / ⊟), never a
  /// Material `Icons.*` symbol. §17 requires the library render
  /// bare, and the shipped `+`/`−` and `⧉`
  /// glyphs are the precedent the amendment's condition 2
  /// names. The Material-icon branch of the amendment stays
  /// unexercised on purpose: `Icons` is a `material.dart`
  /// symbol and importing it here would be the 27th
  /// `deprecated_member_use` plus a Material dependency in a
  /// widgets-only library (§15's verified technical constraint).
  final String glyph;

  /// The accessible name AND the tooltip text: one
  /// expression, so what a screen reader hears cannot drift from what a
  /// hover shows (amendment 40's duty, and the amendment's
  /// condition 1).
  final String label;

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return _TapArea(
      keyName: keyName,
      hint: label,
      onTap: onTap,
      minHitTarget: const Size.square(_kAisetMinTouchTarget),
      child: _QuickCommandSquare(glyph: glyph),
    );
  }
}

/// The painted half of a [_QuickCommand]: a bordered square with the
/// glyph centred in it.
///
/// A PAINT-ONLY widget — no semantics, no gesture, no focus, and
/// deliberately no key: the keyed node a test or a host addresses
/// is `_TapArea`'s own `KeyedSubtree`/`Semantics`, which
/// IS the 44 px hit box, so a second key here would give one control two
/// addresses and let a test measure the paint while believing it
/// measured the target.
///
/// Mirrors `_ToggleCircle`'s role (a `DecoratedBox` from existing
/// theme roles with a bold centred glyph, so a
/// glyph-only control reads as a control and not as a
/// stray character) and reuses its exact
/// glyph box — [_quickGlyphSide], the same
/// `toggleSlot − glyphGap` the row button paints — which is what makes
/// the two glyphs of the `+`/`−` family one visual size across the
/// chrome and the tree at ANY density a host configures.
///
/// The outline is `paint.border` at 1 px: the neutral command
/// outline every other chrome control uses when it is neither
/// emphasized nor focused. The fill is the
/// §6 round button's accent at low alpha — reused because it is
/// the library's existing signal for "this small glyph is a
/// command". The focus ring is NOT painted here: `_TapArea`
/// wraps its child in `_FocusRing`, whose inset
/// follows whatever box it is given, so the ring traces the
/// square rather than the enlarged transparent hit box — the same
/// property AISET-8's corner-tap test relies on for the row chips.
class _QuickCommandSquare extends StatelessWidget {
  const _QuickCommandSquare({required this.glyph});

  /// The localized text glyph to centre in the square.
  final String glyph;

  @override
  Widget build(BuildContext context) {
    final paint = AisetPaint.of(context);
    final double side = _quickGlyphSide(paint);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: paint.accent.withValues(alpha: _kAisetToggleFillAlpha),
        border: Border.all(color: paint.border),
        borderRadius: BorderRadius.circular(paint.radii.button),
      ),
      child: SizedBox(
        width: side,
        height: side,
        child: Center(
          child: Text(
            glyph,
            // The §6 rule, restated for the same reason: the WEIGHT
            // makes a single character legible as a control at a glance,
            // while the SIZE stays `typography.control` so the painted-text
            // theme pins (`theme_painted_text_test.dart`) keep
            // naming one role for one kind of label.
            style: paint.typography.control
                .merge(TextStyle(color: paint.accent, fontWeight: FontWeight.bold)),
          ),
        ),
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
