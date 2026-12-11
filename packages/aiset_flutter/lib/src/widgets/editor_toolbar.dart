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

/// The header bar (`proposal_ui_update1.md` §7): the SIX equal-width
/// primary controls `Validate · Apply changes (N) · Discard · Reload ·
/// Details · Tools…`, plus the dirty indicator.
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
///    `toolbar-operations`) are retired with that defect.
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
///    nothing the principal's permissions do not already give).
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

  /// The `toolbar-tools` entries in §7's order: the raw source view,
  /// the two document transfers, then the two read-only diagnostics
  /// (Source · Export JSON5 · Import JSON5 · Doctor · Last known
  /// good). Reload is NOT one of them — §6/§7 made it a primary-row
  /// button, and it is a different operation from Discard.
  ///
  /// The entry KEYS are the ones slices 4d/UI-2a/UI-3/UI-4a/UI-5
  /// shipped with, so a test or a host that addresses a command by key
  /// addresses the SAME affordance; only how it is reached moved.
  ///
  /// A `null` `onTap` is the seam's own disabled-entry shape
  /// (§D0): the row stays PRESENT but greyed and inert, never
  /// hidden and never faked, and its hint names the missing seam.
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
      // (plus the dirty chip's line). The menu is NOT a row of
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
          AisetChrome.presentMenu(
            context,
            keyName: 'toolbar-tools',
            items: _toolsItems(chrome),
            visible: _toolsExpanded,
            anchor: _toolsAnchor,
            onClose: widget.onToolsClose,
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
