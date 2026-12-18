part of 'aiset_editor.dart';

// The row widgets of the default tree (slice 3b).
//
// Everything here is built from WIDGETS-LAYER primitives only
// (no Material leaf controls, no forced theme): a row is a key +
// type chip + value column + indicator chips, the inline
// editor is an [EditableText] with plain buttons, and the whole
// file reads its chrome text from the generated `AppLocalizations`
// (slice 3e-i migrated the interim `l10n_strings.dart` to ARB;
// DECISION(interim-l10n) is CLOSED, see the library doc's
// DECISION(l10n-ancestor)).
//
// Commands leave through the CONTROLLER and nothing else
// (HUI-09): the inline editor's commit calls
// [AisetEditorController.stageOperation] +
// [AisetEditorController.validatePending]; the service re-checks the
// batch on apply. The canEdit conjunction on a row is the
// controller's documented RENDER hint — it enables/disables
// affordances, it authorizes nothing.

// -- the palette -------------------------------------------------------------

// DECISION(interim-palette) is CLOSED by slice 3e-ii: the const
// colors lived here until the semantic `AisetTheme` tokens of
// `SPEC.md` amendment 20 arrived (`src/theme/aiset_theme.dart`
// — its file doc lists every interim value each token extracted).
// T-91c2 (ruling R5) moved the standard color roles
// onto the ambient `ColorScheme` through
// `AisetPaint.of(context)` (`theme_resolve.dart`): under the shell
// default the scheme IS the token projection (equal by
// construction, pinned by `test/theme_resolver_test.dart`), so
// amendment 16's no-forced-theme bare render keeps its exact
// pixels, and a host theme now drives editor
// text — which is amendment 48.1's point.
//
// S4f (`SPEC_.md` amendment 48.1) retires the palette's one remaining
// "style-less" rule: primary text NO LONGER sets no color. Under
// `AisetSettingsApp` the inherited style is Flutter's private
// `_errorTextStyle` (red, monospace, 48 px, yellow double underline),
// and `Text` merges into it, so a style-less line rendered as
// the red-monospace defect in the screenshots. Every line here
// therefore names BOTH a shape and a palette role, and
// `AisetEditor` installs a real `DefaultTextStyle` for the
// subtree as the structural backstop. Colors remain
// decorative: no meaning rides on a color alone (every state also
// carries TEXT — amendment 40's rule).

// -- the row ------------------------------------------------------------------

/// The CAP of the shared NAME column (`proposal_1.md` VISUAL row 2:
/// "Align names and values across siblings").
///
/// The column is CONTENT-SIZED, not fixed: `AisetEditorState.build`
/// measures the names the VISIBLE rows actually paint and every row of
/// that rendering shares the result — `min([this], widest
/// painted name)`, then gated per row against what the value
/// column needs beside it ([_AisetRowGrid]). So 260 is the MOST a name cell
/// may be given and the number the two-column threshold is capped
/// by — it is no longer the width itself, which is what
/// `local_aiset_bug_report1.md` AISET-2 measures: the hard 260 px column
/// began 272 px from the content edge whatever the title was, so a
/// ~60–90 px title opened ~180–210 px of dead space on every row.
///
/// Why 260 as the cap: the widest ordinary title in the shipped demo
/// fixtures is `Subtitle languages`
/// (`examples/basic_editor/assets/settings_descriptor.json5`), ~130 px at the
/// 16 px `title` shape over ~840 px of English text — well over
/// anything a descriptor realistically names one
/// setting with. 260 px fits ~200 px of that text at the
/// `title` shape, i.e. a two-word label on one line, and it
/// still leaves 542 px of the 840 px form cap for the value plus
/// the flag group, so the wide layout never wraps the flags of a
/// normal row. The inline value editor's own field
/// (`spacing.fieldWidth` = 240) also stays inside the value column, so
/// opening an editor does not force the row into the stacked
/// shape.
///
/// NOT a theme token: like [_kAisetFormMaxWidth] this is a layout constant of
/// the form, and `AisetSpacing` has no "name column" role to reuse
/// (`spacing.fieldWidth` is the inline editor's field, a
/// different thing). A host that restyles the editor's theme therefore
/// changes the TEXT METRICS the column is measured from — the column
/// follows the painted names — and never needs a second
/// geometry knob.
const double _kAisetNameColumnMaxWidth = 260;

/// The narrowest NAME CELL a row may be handed and still take the
/// two-column shape.
///
/// The cell of a row at depth `d` is the shared column MINUS its depth
/// indent (`shared − spacing.indent * d`): pulling the cell back by the
/// indent is what keeps the value column at one x for every depth
/// (report2/AISET-10, A-II), so a deeply nested row is left with
/// a narrower cell than a shallow one. Below this floor the remainder is
/// a fragment of a column and the row takes the content-aware flow shape
/// instead — the honest degradation, and the one the report asks for
/// ("Keep the compact flow shape for genuinely narrow rows, but align the
/// value column whenever the fixed columns fit").
const double _kAisetNameColumnUsableMinWidth = 48;

/// The gap between the name column and the value group of a two-column
/// row. A plain layout constant (see [_kAisetNameColumnMaxWidth]): it is
/// the visual separation of the two COLUMNS, not a chip or run
/// gap, so reusing `spacing.chipGap` (6) would read as a
/// coincidence and inventing a theme role would be the
/// palette change `proposal_1.md` 123-125 forbids.
const double _kAisetValueColumnGap = 12.0;

/// The smallest side a pointer-operated control's HIT box may have.
///
/// `local_aiset_bug_report2.md` AISET-8 measures the row's structural
/// affordances at ~23 px ("the smallest tappable elements on the screen")
/// against the 44 logical px every platform touch guideline
/// asks a thumb. It is a floor and NOT a size: a control already wider
/// than this keeps its own width, and the PAINTED part keeps its
/// density-token size (see [_MinHitTarget]) — the enlargement is the
/// transparent hit area, exactly the "or a
/// transparent hit area of that size" the report allows.
/// The row's structural affordances (AISET-8) reach this
/// minimum transparent HIT box while their painted chip keeps
/// its density size. 44 logical px is the touch-target floor the
/// report measures the ~23 px chips against.
///
/// It is deliberately a bare layout constant and NOT a theme token:
/// it is a platform accessibility FLOOR, not a scale the host tunes,
/// and `AisetSpacing` has no "minimum touch target" role to reuse
/// (`spacing.toggleSlot` is the tree's alignment slot and is shared
/// with `export_panel.dart`'s checkbox, so overloading it would move
/// the whole row grid — see `proposal_ui_update1.md` §6
/// and the round's report).
const double _kAisetMinTouchTarget = 44.0;

/// The cross-axis alignment of a row's first line: `center` when the
/// line carries the structural affordance cluster, `start` when it
/// does not ([ui-6/D2](proposal_ui_update1.md) §15).
///
/// THIS IS THE RULED NORM, NOT A WORKAROUND. The reviewer raised
/// the consequence — on a cluster row with a TWO-line name
/// column (technical details open) the title sits ~6.5 px off the value's
/// centre line where a cluster-less row measures 1.0 px
/// (both figures re-measured on this tree, ui-6b) — and
/// offered either to pin the centred reading or to abandon
/// it. The USER RULED ON 2026-12-13: THE CENTRED READING IS THE
/// NORM. A cluster-bearing row centres its NAME COLUMN on the
/// 44 px affordance band, and title and value are
/// PERMITTED to differ vertically on such a row, by at most
/// about half that band. The alternative (always `start`,
/// delete this helper) was REJECTED, so do not
/// "simplify" the ternary back to a constant:
/// `editor_row_alignment_test.dart` CHIP-07 pins the
/// centring positively and dies on its own if this function
/// stops depending on the cluster (reviewer mutation M-E, measured
/// 7.5 px off the band on `/tags`).
///
/// WHY THE DEPENDENCE ON THE CLUSTER IS THE POINT:
///
///  * A chip's hit box is [_kAisetMinTouchTarget] tall, so an
///    inline cluster makes the first line 44 px tall while its text is
///    16. TOP-aligned, the name column paints at the top of that band
///    while the value group and the chips sit in its middle
///    (`WrapCrossAlignment.center`) — the row reads as two unaligned
///    fragments, i.e. the "tearing the element apart by height" the
///    user reported, re-opened one level down. Centring is what makes
///    such a row read as one line with affordances on it.
///  * A row WITHOUT a cluster has no band to be centred on, and
///    `ui01_breakpoint_test.dart:201` pins its one-centre-line property
///    (title, value and type chip within 1 px with the details
///    open). That is a first-line-top reading, true only under
///    `start`, so a cluster-less row keeps it. Measured: flipping this
///    helper to always-centre dies at exactly that
///    pin (reviewer mutation M-D, confirmed by this round).
///
/// The two sets of rows are DISJOINT, which is what makes the rule
/// one law with one exception rather than a compromise
/// between two pins: the affordance cluster exists only on a container
/// with an `add` affordance and on an item with remove/rename/move
/// (`_actionLine`), and every row the centre-line pin
/// measures — `/ui/voice`, the fixture's part-complete leaf with the
/// description and the stored key — renders no cluster at all. A
/// cluster-less row is therefore laid out byte-identically to the
/// pre-ui-6 shape, and the ruling never reaches it.
/// CHIP-07 asserts the disjointness as a precondition so a future row
/// that grows both a cluster and a key line cannot silently move
/// the boundary.
///
/// A function rather than an inline ternary because BOTH
/// rows of the first line need it: [_NodeRow._firstLine] and the
/// two-column row inside [_NodeRow._titleAndValue], which must agree
/// or the name column and the value group drift apart within
/// the same line.
CrossAxisAlignment _aisetFirstLineCross(Widget? actions) =>
    actions == null ? CrossAxisAlignment.start : CrossAxisAlignment.center;

/// The alpha of the expand/collapse button's fill circle
/// (`proposal_ui_update1.md` §6). The circle is `paint.accent` at this
/// low alpha so it reads as a soft button behind the AA-readable
/// accent glyph rather than a solid disc that would drop the glyph's
/// contrast; it is a paint role applied in code, not a new palette
/// entry.
const double _kAisetToggleFillAlpha = 0.12;

/// One row of the tree. Keyed by pointer (in the parent's
/// list) so the row STATE (the inline editor of this path)
/// survives unrelated rebuilds and lands on the right node after an
/// external reordering — the plain-index identity caveat of
/// amendment 17 is held off by the ValueKey.
class _NodeRow extends StatelessWidget {
  const _NodeRow({
    super.key,
    required this.controller,
    required this.rowDecorator,
    required this.binding,
    this.isSectionHeader = false,
    required this.isOpen,
    required this.staged,
    required this.structuralStaged,
    required this.errors,
    required this.isEditing,
    required this.isAdding,
    required this.isRenaming,
    required this.isRevealed,
    required this.isHighlighted,
    required this.showTechnicalDetails,
    required this.canAddChild,
    required this.canRemoveRow,
    required this.canRenameRow,
    required this.canMoveUp,
    required this.canMoveDown,
    required this.onToggle,
    required this.onEdit,
    required this.onEdited,
    required this.onAddStart,
    required this.onAddSubmit,
    required this.onAddCancel,
    required this.onRemoveTap,
    required this.onRenameStart,
    required this.onRenameSubmit,
    required this.onRenameCancel,
    required this.onMove,
    required this.onRevealToggle,
  });

  final AisetEditorController controller;
  final Widget Function(BuildContext context, String path, Widget defaultContent)?
      rowDecorator;
  final _NodeBinding binding;

  /// Whether this row IS the section header of `proposal_1.md`
  /// VISUAL row 2, as amended by `proposal_ui_update1.md` §5: true for a
  /// TOP-LEVEL CONTAINER only, so the container's own line is the one
  /// header and its title also carries the `header` landmark for a screen
  /// reader. The retired separate heading widget painted the same
  /// resolved title a second time above the row; this flag is where that
  /// landmark now lives. It changes SEMANTICS only — the painted style and
  /// the shared name column stay the row's own, so no ALIGN pin moves.
  final bool isSectionHeader;

  /// Whether a container row renders its children (ignored by leaves).
  final bool isOpen;

  /// The staged `set` for this pointer, if any (pending badge).
  final AisetOperation? staged;

  /// Whether ANY staged operation (set/add/remove/rename/
  /// move/drop) badges this row.
  final bool structuralStaged;

  /// The CURRENT validation's blocking issues for this path
  /// (error chips).
  final List<AisetIssue> errors;

  /// Whether the inline scalar editor is open on this row.
  final bool isEditing;

  /// Whether the inline add mini-form is open on this row.
  final bool isAdding;

  /// Whether the inline rename mini-form is open on this row.
  final bool isRenaming;

  /// Whether a readable secret row shows its value
  /// explicitly (amendment 44's explicit reveal).
  final bool isRevealed;

  /// Whether a reveal (slice 3d) just focused this row: a brief
  /// background highlight, an honest no-op where the row
  /// is already visible (the amendment-15 reveal/focus affordance;
  /// this slice adds no scroll-into-view machinery —
  /// finding S3D-SCROLL-01).
  final bool isHighlighted;

  /// Whether the GLOBAL technical-details disclosure is open
  /// (`proposal_1.md` VISUAL row 2): `row-key:<pointer>` and
  /// `row-type:<pointer>` render ONLY while this is true. Nothing else
  /// is conditional on it — the security, read-only, required/const,
  /// pending and invalid indicators stay rendered either way, and the
  /// descriptor description line is not technical
  /// data.
  final bool showTechnicalDetails;

  // -- structural affordance gating (controller RENDER hints
  //    AND the snapshot's own secret-withholding; the SERVICE
  //    is the authority on apply, HUI-09) --
  final bool canAddChild;
  final bool canRemoveRow;
  final bool canRenameRow;
  final bool canMoveUp;
  final bool canMoveDown;

  final VoidCallback onToggle;
  final VoidCallback onEdit;
  final VoidCallback onEdited;
  final VoidCallback onAddStart;
  final Future<void> Function(String key, String value) onAddSubmit;
  final VoidCallback onAddCancel;
  final VoidCallback onRemoveTap;
  final VoidCallback onRenameStart;
  final Future<void> Function(String newKey) onRenameSubmit;
  final VoidCallback onRenameCancel;
  final void Function(int delta) onMove;
  final VoidCallback onRevealToggle;

  @override
  Widget build(BuildContext context) {
    final chrome = chromeOf(context);
    final paint = AisetPaint.of(context);
    // The row-grid geometry of the current rendering: the
    // ONE content-sized name column and the ONE content inset
    // the editor's form wrapper measured and shares
    // ([_AisetRowGrid]). Read ONCE here and threaded down, because a
    // `StatelessWidget` has no `context` of its own to read at in
    // a helper.
    final grid = _AisetRowGrid.maybeOf(context);
    final inset = grid?.contentInset ?? paint.density.rowHorizontal;
    final nameCell = _nameCell(paint, grid?.sharedNameColumnWidth);
    // ui-6/D2: the affordance cluster is ONE TRAILING PART OF THE
    // FIRST LINE, so it is threaded into the line that owns it rather
    // than appended to this `Column`. Read once here:
    // both the wide and the compact shape need the same widget.
    final actions = _actionLine(chrome, paint);
    // The row's depth slot: one `spacing.indent` step per tree
    // level. s4p-align ALIGN-01 keeps it as the ONE left edge every
    // line of the row shares — report2/AISET-11 (B) moved it OUT of
    // the block's padding and onto the lines INSIDE it, so the padded
    // box is the tree's content column at every depth. That is what
    // lets the separator sit inside the content column while the
    // reveal highlight keeps spanning the row full-bleed, and
    // it is what lets the value column ignore the depth (A-II): the
    // slot is a KNOWN width the name cell absorbs.
    final depthSlot = paint.spacing.indent * binding.depth;
    final defaultContent = Container(
      // The inset is the tree's ONE content column
      // (`density.rowHorizontal`, or the form's `gutter` inside the
      // compact breakpoint — [_AisetRowGrid.insetFor]) applied to
      // BOTH sides, so the content box, the separator inside it and
      // the section heading beside it share one left and right
      // edge. The DEPTH is not part of this padding: it is
      // `depthSlot`, added to the lines inside the box.
      padding: EdgeInsets.symmetric(
          horizontal: inset, vertical: paint.density.rowVertical),
      // The reveal highlight is a DECORATION toggle only: a
      // key here would change `Widget.canUpdate` between frames
      // and remount the row subtree, destroying an open
      // inline editor (amendment 17). The box this paints is
      // the ROW's own box — full width, every depth — which is
      // the geometry report2/AISET-11 asks to keep. The bottom
      // hairline left this decoration and became the inset
      // `_separator` child, because a border belongs to its box
      // and this box must stay full-bleed.
      decoration: BoxDecoration(
        color: isHighlighted ? paint.revealHighlight : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _firstLine(chrome, paint, depthSlot, nameCell, actions),
          if (_resolvedDescription(controller, binding) case final String help)
            Padding(
              // ALIGN-01: the description line shares the row's depth
              // edge.
              padding: EdgeInsets.only(
                  left: depthSlot, top: paint.spacing.micro),
              // ui-5 (report2/AISET-7): descriptor CONTENT, read-only
              // display → a selectable cell. The region goes INSIDE the
              // padding so its box is the line's own box, and
              // ALIGN-01's shared depth edge therefore cannot move.
              child: _AisetSelectableCell(
                selectKey: 'row-select:row-description:${binding.path}',
                child: Text(
                  help,
                  key: ValueKey<String>('row-description:${binding.path}'),
                  style: paint.typography.caption
                      .merge(TextStyle(color: paint.secondaryText)),
                ),
              ),
            ),
          // ALIGN-01: the error chips belong to the row's depth
          // edge too. (The structural affordances no longer
          // appear in this list at all: ui-6/D2 moved them into
          // [_firstLine]'s flow, where the content-aware
          // shape can decide inline-vs-own-run. See
          // the note below the description line.)
          for (final issue in errors)
            Padding(
              padding: EdgeInsets.only(left: depthSlot),
              child: _errorChip(issue, paint),
            ),
          // `proposal_ui_update1.md` §4, as NARROWED by the user on
          // 2026-12-12 (§15, ui-6/D2): the structural affordances are
          // a TRAILING PART OF THE ROW'S FIRST LINE, never a band of
          // their own. They are therefore handed to
          // [_titleAndValue]/[_flow] and appended to the value
          // group there; nothing is added to this
          // `Column`. The retired shape here was an
          // always-separate `Align`+`Wrap` line, and that is the
          // measured defect: 492 px of dead space between the row's
          // text and its one chip, and a 71 px row for 16 px of
          // text.
          _separator(paint),
        ],
      ),
    );
    final decorator = rowDecorator;
    return decorator == null
        ? defaultContent
        : decorator(context, binding.path, defaultContent);
  }

  /// The ONE name cell this row's two-column shape gets: the shared
  /// column of the current rendering — measured from the names the
  /// visible rows actually paint — LESS this row's depth slot.
  ///
  /// The subtraction is the whole of report2/AISET-10's A-II. The first
  /// line spends `spacing.indent * depth` on its depth slot, so a cell
  /// of `shared` would push the value group `indent * depth` further
  /// right per level (the measured symptom the report names: x≈625 at
  /// depth 0 vs x≈664 at depth 1). A cell of
  /// `shared − indent * depth` puts the value group at
  /// `inset + toggleSlot + shared + gap` for EVERY depth: the name
  /// column is what the indent eats into, which is precisely
  /// "indentation applies to the name only, not to the whole row's
  /// value column", and the cross-sibling alignment the
  /// shared column exists for is preserved.
  ///
  /// With no grid above the row — a `_NodeRow` mounted outside
  /// `AisetEditor`'s form wrapper, which no shipped host does — this
  /// falls back to the retired FIXED cap, i.e. the
  /// pre-AISET-2 shape rather than a third one.
  double _nameCell(AisetPaint paint, double? sharedNameColumnWidth) {
    final shared = sharedNameColumnWidth ?? _kAisetNameColumnMaxWidth;
    final cell = shared - paint.spacing.indent * binding.depth;
    return cell < 0 ? 0 : cell;
  }

  /// The row's bottom rule, inset to the CONTENT column of the tree
  /// instead of spanning the physical width of the form
  /// (report2/AISET-11: "every row separator spans the full viewport
  /// width, so at 390 px the tree looks full-bleed").
  ///
  /// It is the hairline the row block's `decoration` used to
  /// paint: the same `paint.border` role, so a host `ColorScheme` still
  /// drives it (pinned by `theme_resolver_test`), and the same
  /// `radii.borderWidth` width. It is a plain content column rather
  /// than a depth-indented line: the block's own padding is the inset
  /// and the rule takes the full padded width, so every row draws
  /// it at one left and right edge whatever its depth.
  ///
  /// A `ColoredBox` and not a `BorderSide` is the point: a border belongs
  /// to the box that carries it, and the box that must stay full-bleed
  /// for the reveal highlight is the row's, not the rule's.
  Widget _separator(AisetPaint paint) {
    // The hairline the row block's `decoration` used to carry, now a
    // child of the PADDED content box, so the rule starts and ends at
    // the inset the block already padded and stays at
    // one x for every depth (report2/AISET-11's
    /// "separators inset to the content column, not the physical
    // screen edge").
    //
    // The `LayoutBuilder` is not decoration: a childless box in a
    // `Column` SHRINK-WRAPS its cross axis, i.e. a plain
    // `ColoredBox` here paints a 0 px rule. The builder reads the
    // content width the padded box hands down and gives the rule
    // exactly it.
    //
    // A `ColoredBox` and not a `BorderSide` is the point: a border
    // belongs to the box that carries it, and the box that must stay
    // full-bleed for the reveal highlight is the row's, not the
    // rule's. Same `paint.border` role (so a host `ColorScheme`
    // still drives it, pinned by `theme_resolver_test`) and
    // same `radii.borderWidth` hairline.
    return SizedBox(
      key: ValueKey<String>('row-separator:${binding.path}'),
      height: paint.radii.borderWidth,
      child: LayoutBuilder(
        builder: (context, constraints) => SizedBox(
          width: constraints.maxWidth.isFinite ? constraints.maxWidth : 0,
          child: ColoredBox(color: paint.border),
        ),
      ),
    );
  }

  /// The structural affordance cluster (slice 3c): add (a
  /// container row), remove, rename, and the move
  /// up/down pair — each rendered ONLY where the
  /// editor offers it (the controller's `canAdd`/`canRemove`/
  /// `canRename`/`canMove` RENDER hints AND, for a hidden-secret
  /// row, nothing at all — see `aiset_editor.dart`'s gating).
  /// The affordances STAGE operations; Apply commits
  /// the batch (`SPEC.md` amendment 8). A row with a
  /// form already open renders no line (one affordance
  /// in flight at a time).
  ///
  /// The result is a TRAILING PART OF THE ROW'S FIRST LINE, handed up to
  /// [_titleAndValue]/[_flow] and never a line of the row's
  /// `Column`: `proposal_ui_update1.md` §4 as NARROWED by the user on
  /// 2026-12-12 (§15, ui-6/D2) — "надо переносить их вниз только если они
  /// не влезают, и без огромного отступа".
  ///
  /// The name is kept although it is no longer a LINE of its own:
  /// §4, the ui-r1c ledger and `local_aiset_bug_report2.md` all
  /// name `_actionLine`, and its cluster key
  /// `row-actions:<path>` plus the per-chip keys
  /// `row-action-<verb>:<path>` (which this method still mints
  /// unchanged) are what ALIGN-01/04, HT-01..03, the structural
  /// command/search suites and the tooltip suite address. A
  /// rename here would be churn that breaks that audit trail for no
  /// behavior change.
  Widget? _actionLine(AppLocalizations chrome, AisetPaint paint) {
    if (isAdding || isRenaming || isEditing) return null;
    // AISET-8: every affordance on this line is a THUMB target, so
    // each one gets the minimum hit box. The box is the control's
    // own (`_TapArea`), the painted `_ChipBox` inside it keeps its
    // density-token size, and the `Wrap` still measures each child
    // at its hit box — which is why this does not move
    // a left edge (see the note on [_MinHitTarget]).
    const Size minHit = Size.square(_kAisetMinTouchTarget);
    final buttons = <Widget>[
      // The add affordance of a CONTAINER row (an array
      // append or a dynamic-key object). The absent-key
      // row's create lives in the value column instead.
      if (canAddChild && binding.isContainer)
        _TapArea(
          keyName: 'row-action-add:${binding.path}',
          hint: chrome.hintAddChild,
          onTap: onAddStart,
          minHitTarget: minHit,
          child: _ChipBox(
            label: chrome.actionAddDisabled,
            foreground: paint.primaryText,
            keyName: 'row-action-add-label:${binding.path}',
          ),
        ),
      if (canRemoveRow)
        _TapArea(
          keyName: 'row-action-remove:${binding.path}',
          hint: chrome.hintRemove,
          onTap: onRemoveTap,
          minHitTarget: minHit,
          child: _ChipBox(
            label: chrome.actionRemove,
            foreground: paint.primaryText,
            keyName: 'row-action-remove-label:${binding.path}',
          ),
        ),
      if (canRenameRow)
        _TapArea(
          keyName: 'row-action-rename:${binding.path}',
          hint: chrome.hintRename,
          onTap: onRenameStart,
          minHitTarget: minHit,
          child: _ChipBox(
            label: chrome.actionRename,
            foreground: paint.primaryText,
            keyName: 'row-action-rename-label:${binding.path}',
          ),
        ),
      if (canMoveUp)
        _TapArea(
          keyName: 'row-action-up:${binding.path}',
          hint: chrome.hintMoveUp,
          onTap: () => onMove(-1),
          minHitTarget: minHit,
          child: _ChipBox(
            label: chrome.actionMoveUp,
            foreground: paint.primaryText,
            keyName: 'row-action-up-label:${binding.path}',
          ),
        ),
      if (canMoveDown)
        _TapArea(
          keyName: 'row-action-down:${binding.path}',
          hint: chrome.hintMoveDown,
          onTap: () => onMove(1),
          minHitTarget: minHit,
          child: _ChipBox(
            label: chrome.actionMoveDown,
            foreground: paint.primaryText,
            keyName: 'row-action-down-label:${binding.path}',
          ),
        ),
    ];
    if (buttons.isEmpty) return null;
    // ui-6/D2 (`proposal_ui_update1.md` §4 as NARROWED by the user
    // on 2026-12-12): the cluster is ONE PART of the row's
    // content flow, appended after the value group, and the
    // content flow is what decides whether it fits.
    //
    // WHY A `Wrap` AND NOT AN `Align`+`Wrap`, and why that is the
    // whole defect: an `Align` with the default `widthFactor: null`
    // FILLS the incoming `maxWidth` unconditionally. That is exactly
    // right for a band, where filling the row and then placing
    // the chips at the band's own right edge IS the
    // "hug the right edge" behaviour. It is wrong for a trailing
    // part of a line: the filled box becomes
    // the row's dead space, and the chips — one `add`,
    // 44 px of hit box — land 400+ px from the text they act on, on a
    // line of their own. The measured pair this
    // replaces: 492 px void, 71 px row for 16 px of text.
    //
    // A shrink-wrapping `Wrap` (loose cross-axis inside the outer
    // flow) keeps the cluster at its OWN width, so the
    // content-to-cluster distance is the flow's own
    // `spacing.chipGap` and never a fraction of the row width.
    //
    // A chip that does not fit in the run drops to a run of its
    // own INSIDE this Wrap (`runSpacing: formGap`, the shipped
    // intra-cluster rhythm), which is the "move down only if
    // they do not fit" half of the ruling; the cluster as a whole
    // moves to a run of its own in the OUTER flow when it cannot fit
    // the line at all. Either way nothing crosses the content inset,
    // and no `Align` is needed to make it so.
    return Wrap(
      key: ValueKey<String>('row-actions:${binding.path}'),
      spacing: paint.spacing.chipGap,
      runSpacing: paint.spacing.formGap,
      children: buttons,
    );
  }

  /// The row's first line: the depth slot, the leading toggle slot, the
  /// name/value flow and — when the editor offers them — the row's
  /// structural affordances as a trailing part of that same
  /// flow ([actions], ui-6/D2).
  ///
  /// s4p-align ALIGN-01's one left edge per depth survives — the box pads
  /// its content at a CONSTANT inset now (report2/AISET-11), so the
  /// depth is one leading slot HERE and the same
  /// `indent * depth` padding on each following line of the row.
  /// What deliberately does NOT follow the depth is the SECOND column of
  /// this line: [_titleAndValue] hands the name cell the shared
  /// column MINUS this slot, so the value group starts at one
  /// depth-independent x (report2/AISET-10, A-II).
  Widget _firstLine(AppLocalizations chrome, AisetPaint paint,
      double depthInset, double nameCell, Widget? actions) {
    // The cross-axis alignment depends on the cluster: see
    // [_aisetFirstLineCross], which records the two pinned
    // properties that forced the choice.
    return Row(
      crossAxisAlignment: _aisetFirstLineCross(actions),
      children: [
        if (depthInset > 0) SizedBox(width: depthInset),
        _toggleSlot(chrome, paint),
        Expanded(child: _titleAndValue(chrome, paint, nameCell, actions)),
      ],
    );
  }

  /// The expand/collapse affordance: a tappable glyph for a
  /// container, a spacer otherwise (amendment 15's expandable
  /// objects and arrays).
  ///
  /// s4p-align ALIGN-02: BOTH kinds occupy the SAME `toggleSlot`
  /// width, so a container row and a leaf row at one depth start
  /// their chip/title/value columns at one x. The glyph is
  /// laid out INSIDE the token slot (the old
  /// glyph-width + `glyphGap` flow made the container slot
  /// font-dependent and narrower than the leaf spacer).
  ///
  /// S4f-accent: the glyph is the FIRST accent paint site —
  /// `SPEC_.md` amendment 47's `accentColor` is the interactive-affordance
  /// color, and this is the affordance that opens a container. It
  /// paints accent TEXT (the shipped accent clears WCAG AA on the page
  /// and on white, so this stays readable); the §6 circle behind it is
  /// the SAME role at a low alpha, i.e. a button shape, not a
  /// second text color.
  ///
  /// `proposal_ui_update1.md` §6 adds the button BEHIND that text: a
  /// filled circle (a `DecoratedBox` in the accent role at a low alpha,
  /// no new palette entry, no Material) with a bold glyph centred on
  /// it. The circle's diameter is the width the glyph already had inside
  /// the slot (`toggleSlot − glyphGap` = 16) and the circle+gap row is
  /// exactly the old `toggleSlot` (26) wide and the
  /// existing first-line height (16) tall, so ALIGN-02's shared leading
  /// edge, the name-column x, the value-column x and the row height are
  /// all unchanged. The §6 "≥44 hit area" half is NOT done here: a real
  /// ≥44-wide tappable box needs `spacing.toggleSlot` itself to
  /// be 44 (every `RenderBox.hitTest` gates on its own box, so a
  /// smaller flow slot cannot host a larger live hit area) — see the
  /// round's report.
  Widget _toggleSlot(AppLocalizations chrome, AisetPaint paint) {
    if (!binding.isContainer) {
      return SizedBox(width: paint.spacing.toggleSlot);
    }
    final glyph =
        isOpen ? chrome.glyphExpanded : chrome.glyphCollapsed;
    return SizedBox(
      width: paint.spacing.toggleSlot,
      child: _TapArea(
        keyName: 'row-toggle:${binding.path}',
        hint: '${_resolvedTitle(controller, binding, chrome)} ($glyph)',
        onTap: onToggle,
        child: _ToggleCircle(
          // Density/theme driven: a host that re-scales
          // `AisetSpacing` re-scales the button with it.
          diameter: paint.spacing.toggleSlot - paint.spacing.glyphGap,
          gap: paint.spacing.glyphGap,
          fill: paint.accent.withValues(alpha: _kAisetToggleFillAlpha),
          child: Text(
            glyph,
            // §6's "thicker glyph". The SIZE stays
            // `typography.control` — `theme_painted_text_test.dart`
            // pins it — so the WEIGHT thickens the stroke without
            // fighting that pin and without changing the glyph's box.
            style: paint.typography.control.merge(TextStyle(
                color: paint.accent, fontWeight: FontWeight.bold)),
          ),
        ),
      ),
    );
  }

  /// The row's content flow: the name column (title plus, while
  /// the technical details are shown, the stored key), the value
  /// group (value plus the state/type indicator chips) and, when the
  /// editor offers them, the structural affordance cluster
  /// ([actions], ui-6/D2) as the LAST part of that flow.
  ///
  /// `proposal_1.md` VISUAL row 2 asks for BOTH a columnar
  /// form and a compact screen that "stacks within a section
  /// instead of shrinking the controls", so the shape is chosen from the
  /// width the row actually got:
  ///
  ///  * WIDE — the name cell and a workable value column fit: a
  ///    two-column `Row`. The cell is [_nameCell], i.e. the ONE
  ///    content-sized column this rendering measured from the names it
  ///    actually paints (see [_kAisetNameColumnMaxWidth]), LESS this
  ///    row's depth slot — that subtraction is what keeps the value
  ///    group at one x whatever the depth is
  ///    (report2/AISET-10's A-II, and report1/AISET-2's
  ///    "aligned names and values across siblings" WITHOUT the
  ///    fixed 260 px of dead space). A long title soft-wraps INSIDE
  ///    the column (nothing is clipped), which is why the row pays for it
  ///    in height.
  ///  * COMPACT — the cell or the value column would be a fragment: the
  ///    content-aware `Wrap` flow this file shipped before
  ///    (`proposal_1.md` 106-115: a group that does not fit moves to the
  ///    next line whole; controls are never shrunk). No control
  ///    width is reduced either way, and the choice reads the
  ///    row's OWN available width, so deep indentation narrows the
  ///    columns instead of overflowing them. This is the shape
  ///    report2/AISET-10 asks to keep "for genuinely narrow rows".
  ///
  /// The gate is written on the SAME width the columns are built from
  /// (A-IV): the cell must keep a usable width
  /// ([_kAisetNameColumnUsableMinWidth]) and the value column must be left
  /// `spacing.fieldWidth` (240) — the widest single part of the value
  /// group: the inline editor's own field, and thereby the flag group and
  /// a masked-secret value row, exactly as the retired
  /// `2 * 260 + chipGap + 2 * gap` threshold reasoned. A threshold
  /// that no longer matched the column it gates would be a new
  /// defect, so the fixed-260 arithmetic is gone with the fixed column.
  ///
  /// THE AFFORDANCES DO NOT ENTER THAT GATE, and two
  /// invariants are why (§15/ui-6 A4): (a) the value-column x, pinned by
  /// ALIGN-03/UI2-AII, must not move when chips are
  /// present — so [actions] is appended to the value group's
  /// own `Wrap`, AFTER `_valueColumn`, and the gate above
  /// keeps measuring the value column alone; and (c) no
  /// horizontal overflow at any width, which is why the
  /// cluster is a shrink-wrapping part that wraps to its own run
  /// instead of a row that must be wide enough for it.
  ///
  /// Because the cell absorbs the depth slot, this gate is
  /// DEPTH-INDEPENDENT: substituting `flow = content − slot − toggleSlot`
  /// and `cell = shared − slot` cancels the slot on both sides, so every
  /// row of one rendering takes the SAME shape. That is what keeps a
  /// section from mixing a columnar row with a stacked one.
  ///
  /// ALIGN-01 survives: the depth still moves every line of the row, and
  /// the row block's highlight box is still full-bleed. Only the
  /// value column stops moving with it.
  Widget _titleAndValue(AppLocalizations chrome, AisetPaint paint, double cell,
      Widget? actions) {
    final title = _resolvedTitle(controller, binding, chrome);
    final valueFloor = paint.spacing.fieldWidth;
    return LayoutBuilder(
      builder: (context, constraints) {
        final columnsFit = constraints.maxWidth.isFinite &&
            cell >= _kAisetNameColumnUsableMinWidth &&
            constraints.maxWidth >= cell + _kAisetValueColumnGap + valueFloor;
        if (!columnsFit) return _flow(title, chrome, paint, actions);
        return Row(
          // The same rule as [_firstLine] (see
          // [_aisetFirstLineCross] for why it depends on the
          // cluster). It cannot move the VALUE COLUMN's x either way:
          // cross-axis alignment of a horizontal row is
          // vertical only (A4-a, pinned by ALIGN-03 and UI2-AII).
          crossAxisAlignment: _aisetFirstLineCross(actions),
          children: [
            SizedBox(
              width: cell,
              child: _nameColumn(title, chrome, paint),
            ),
            SizedBox(width: _kAisetValueColumnGap),
            Expanded(
              child: Wrap(
                // `WrapCrossAlignment.center`, the SAME
                // run alignment the flow shape uses: the value and its
                // indicator chips share one horizontal line
                // (their TOPS legitimately differ by the
                // field/label size difference), and a
                // group that wraps to a run of its own stays a
                // coherent line inside the column.
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: paint.spacing.chipGap,
                runSpacing: paint.spacing.formGap,
                children: [
                  _valueColumn(chrome, paint),
                  if (_metadata(chrome, paint) case final Widget meta) meta,
                  // ui-6/D2: the affordances trail the value group on
                  // the SAME line, one `chipGap` away. `WrapCrossAlignment
                  // .center` is what keeps the 44 px hit box of a chip
                  // vertically centred against a 16 px text line instead of
                  // hanging below it, and the cluster is
                  // LAST so the value column stays at the flow's
                  // own left edge (A4-a).
                  if (actions case final Widget cluster) cluster,
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  /// The pre-row-2 content-aware flow: title, then the stored key, then
  /// the value group, then the indicator group, then the structural
  /// affordance cluster, each part at its natural width, a part that does
  /// not fit moving to the next run. Used at compact widths
  /// ([_titleAndValue]).
  Widget _flow(String title, AppLocalizations chrome, AisetPaint paint,
      Widget? actions) {
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: paint.spacing.chipGap,
      runSpacing: paint.spacing.formGap,
      children: [
        // No Flexible: Wrap gives each child the
        // row's max width, so a long title soft-wraps in place.
        // S4f: PRIMARY text names its role explicitly (the
        // amendment-48.1 rule that replaced "inherit the host's
        // DefaultTextStyle").
        _titleText(title, paint),
        if (_keyText(chrome, paint) case final Widget keyText) keyText,
        _valueColumn(chrome, paint),
        if (_metadata(chrome, paint) case final Widget meta) meta,
        // ui-6/D2, the COMPACT shape: the cluster is the last
        // part of the same content-aware flow, so it trails the value
        // group on its line and moves to a run of its own
        // WHEN AND ONLY WHEN the run cannot fit it at the 44 px hit
        // floor — which is exactly the `Wrap` rule
        // `proposal_1.md` 106-115 already states for every other
        // part of the row. No `Align`: a filled box here is the
        // dead space this round exists to remove.
        if (actions case final Widget cluster) cluster,
      ],
    );
  }

  /// The name column of the wide shape: the title and, when the technical
  /// details are shown, the stored key under it. Both are the same
  /// widgets (and the same keys) the flow shape renders, so the disclosure
  /// only changes WHERE the key line is, never whether it exists.
  ///
  /// The `Column` is there even with ONE child: the fixed-width
  /// box would otherwise hand the `Text` a TIGHT width and every
  /// title whose key equals it would paint a 260 px-wide
  /// paragraph box. With the column the title is laid out loose inside
  /// the fixed slot in both cases, so a title's own box
  /// never depends on whether its key line is shown.
  Widget _nameColumn(String title, AppLocalizations chrome, AisetPaint paint) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        _titleText(title, paint),
        if (_keyText(chrome, paint) case final Widget keyText)
          Padding(
            // The key is the second line of the NAME
            // column, so it is separated by the
            // same hairline gap the description line uses.
            padding: EdgeInsets.only(top: paint.spacing.micro),
            child: keyText,
          ),
      ],
    );
  }

  /// The row title: PRIMARY text at the `title` shape (S4f's rule that
  /// every line names both a shape and a palette role).
  ///
  /// For a section header row (`proposal_ui_update1.md` §5) the
  /// `header` landmark and the accessible name live on a
  /// [Semantics] wrapper and `excludeSemantics` drops the inner
  /// [Text]'s duplicate announcement — the exact idiom the retired
  /// heading widget used, and the one every other control here uses
  /// ([_TapArea], the panel titles). The painted line stays the
  /// ordinary row title: §5 removes the DUPLICATE
  /// string, it does not restyle the container's own row, so
  /// the shared name column and the ALIGN pins are untouched.
  /// The key stays `row-title:<pointer>` on the [Text].
  Widget _titleText(String title, AisetPaint paint) {
    return _RowTitle(
      title: title,
      paint: paint,
      path: binding.path,
      asSectionHeader: isSectionHeader,
      // `proposal_ui_update1.md` §5's deferred half, shipped by
      // ui-r2c: the descriptor `description` IS the row's help
      // reference, presented through the §40 overlay path on
      // pointer-enter and long press. It is the descriptor's
      // OWN already-localized text (amendments 41/46 resolve it, and
      // amendment 41 says descriptor text is CONTENT, never
      // chrome), so this adds NO ARB string and reuses
      // the exact expression the visible `row-description:` line
      // paints — identity between the two is pinned by this round's suite.
      help: _resolvedDescription(controller, binding),
    );
  }

  /// The stored key as a quiet caption, or `null` when there is
  /// nothing extra to say (the title already IS the key) or
  /// when the technical-details disclosure is collapsed
  /// (`proposal_1.md` VISUAL row 2). Search is unaffected: it walks the
  /// controller's authorized model, not the painted text.
  ///
  /// ui-5 (report2/AISET-7): the key is exactly the string the report
  /// asks to be selectable ("so a user can paste a key path"),
  /// so the cell is selectable while the disclosure is open.
  Widget? _keyText(AppLocalizations chrome, AisetPaint paint) {
    if (!showTechnicalDetails) return null;
    if (binding.key.isEmpty) return null;
    if (_resolvedTitle(controller, binding, chrome) == binding.key) return null;
    return _AisetSelectableCell(
      selectKey: 'row-select:row-key:${binding.path}',
      child: Text(
        binding.key,
        key: ValueKey<String>('row-key:${binding.path}'),
        style: paint.typography.caption
            .merge(TextStyle(color: paint.secondaryText)),
      ),
    );
  }

  /// The value column: the inline editor while editing, the
  /// six-state leaf text otherwise, and the ENABLED add command
  /// on an absent row of the absent-keys view (slice 3c — the
  /// amendment-15 add affordance mounted at 3b's placeholder).
  Widget _valueColumn(AppLocalizations chrome, AisetPaint paint) {
    if (isAdding) {
      // The inline, dialog-less add mini-form (slice 3c): key
      // text + raw value text, exactly the STORED-text
      // rule the 3b scalar editor uses (a `${VAR}` token
      // stays a token). The absent-key row's form asks
      // no key text (the key IS the row); a container's
      // form asks a key only when the container is an
      // object (arrays append with the `-` marker and
      // ignore the field).
      return _InlineStructuralForm(
        kind: _StructuralFormKind.add,
        path: binding.path,
        askKey: !binding.isContainer ? false : binding.node?.type == 'object',
        onSubmit: onAddSubmit,
        onCancel: onAddCancel,
      );
    }
    if (isRenaming) {
      // Inline new-key text edit; the rename is staged, never
      // applied per click.
      return _InlineStructuralForm(
        kind: _StructuralFormKind.rename,
        path: binding.path,
        askKey: false,
        onSubmit: (key, _) => onRenameSubmit(key),
        onCancel: onRenameCancel,
      );
    }
    if (isEditing) {
      return _InlineScalarEditor(
        binding: binding,
        controller: controller,
        initialText: _initialBuffer(binding, staged),
        onCommitted: (text) async {
          final submitted = _scalarSubmission(binding.node?.type ?? 'any', text);
          if (submitted == null) {
            // Incomplete local input stays the editing buffer
            // (amendment 17): nothing is staged, nothing closes.
            return;
          }
          await controller.stageOperation(AisetOperation(
            kind: AisetOperationKind.set,
            path: binding.path,
            valueText: submitted,
          ));
          try {
            // The check is the SERVICE's (HUI-09); its
            // answer renders as chips from the controller state.
            await controller.validatePending();
          } on AisetFailure {
            // A refusal (e.g. a stale revision) is the controller's
            // conflict state for the 3d panel; the draft stands.
          }
          onEdited();
        },
        onCancel: onEdited,
      );
    }
    if (binding.secretHiddenHere) {
      // The minimal read gate of `SPEC_.md` amendment 44: masked +
      // label + reason, NO value text and NO reveal affordance — the
      // value is not in this principal's authorized snapshot, and a
      // button never replaces the service check.
      //
      // ui-5: this line IS a read-only value cell, so it is a
      // selectable one. That discloses nothing: the selectable
      // string is exactly the painted mask, and amendment 44
      // never puts the value here for this reader to begin with.
      return _AisetSelectableCell(
        selectKey: 'row-select:row-value:${binding.path}',
        child: Text(
          _renderLeafValue(chrome, binding,
              valuesAsText: controller.valuesAsText),
          key: ValueKey<String>('row-value:${binding.path}'),
          style: paint.typography.field
              .merge(TextStyle(color: paint.secondaryText)),
        ),
      );
    }
    if (binding.maskedSecret) {
      // Amendment 44 for a reader who MAY see the value: the fixed
      // mask by default, reveal is an explicit action.
      final text = isRevealed
          ? _renderLeafValue(chrome, binding,
              valuesAsText: controller.valuesAsText)
          : chrome.hiddenSecretMask;
      // `Wrap`, not `Row`: a `Row` hands its children an
      // UNBOUNDED main-axis constraint, so the reveal
      // affordance could never shrink to the width the value
      // column has. Measured at 4× on a 360 px form the
      // line asked for 294 px in a 274 px box and the framework
      // reported `RenderFlex overflowed by 20 pixels on the
      // right` (pre-existing: the same 20 px measure on
      // `85a4ead`, i.e. this is not a UI-1 regression, but it is
      // the same defect class as review finding UI1-01 and it
      // breaks the exception-free sweep). A `Wrap` constrains
      // each child to its own width, so the mask line and
      // the reveal command take a run each instead of painting
      // past the edge. `spacing` replaces the explicit gap
      // SizedBox, so a one-run layout is pixel-identical to the
      // old Row.
      return Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: paint.spacing.chipGap,
        runSpacing: paint.spacing.formGap,
        children: [
          // ui-5: the line is selectable exactly as painted, in BOTH
          // states. That discloses nothing new: amendment 44 put this
          // reader IN the group that may see the value, the
          // value is on screen once revealed, and the raw Source
          // body (selectable since slice 4d, with §3's copy button)
          // carries the same bytes. While the row is masked the only
          // selectable string is the mask.
          _AisetSelectableCell(
            selectKey: 'row-select:row-value:${binding.path}',
            child: Text(
              text,
              // S4f: the mask/revealed line is PRIMARY text and
              // paints `fieldText` at the field shape's own size.
              key: ValueKey<String>('row-value:${binding.path}'),
              style: paint.typography.field
                  .merge(TextStyle(color: paint.primaryText)),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          _TapArea(
            keyName: 'row-reveal:${binding.path}',
            hint: isRevealed ? chrome.actionHide : chrome.actionReveal,
            onTap: onRevealToggle,
            // S4f-accent: the second REQUIRED accent paint site —
            // reveal/hide is an interactive affordance, so it
            // carries the accent rather than the secondary text role.
            child: Text(
              isRevealed ? chrome.actionHide : chrome.actionReveal,
              style: paint.typography.caption
                  .merge(TextStyle(color: paint.accent)),
            ),
          ),
        ],
      );
    }
    if (staged != null) {
      // The pending echo: the staged submission (the
      // user's own draft text, not a document value) until the
      // batch is applied. Tapping it re-opens the editor
      // seeded with that draft, so a staged value is fixable
      // in place (a later `set` supersedes the earlier one in the
      // batch — the service's own sequential semantics).
      // ui-5: the echo is the line the user reads before pressing
      // Apply, so it is a display cell. The region wraps the WHOLE
      // cell, the `_TapArea` INCLUDED (see
      // [_AisetSelectableCell] for why the region has to be the
      // OUTERMOST recognizer): the re-open-the-editor command is
      // the deeper recognizer and so stays first in the arena.
      final echo = Text(
        staged!.valueText ?? '',
        key: ValueKey<String>('row-staged:${binding.path}'),
        style: paint.typography.field
            .merge(TextStyle(color: paint.secondaryText)),
        overflow: TextOverflow.ellipsis,
      );
      final Widget echoCell = _opensScalarEditor()
          ? _TapArea(
              keyName: 'row-edit:${binding.path}',
              hint: '${chrome.editorHint}: ${binding.path}',
              onTap: onEdit,
              child: echo,
            )
          : echo;
      return _AisetSelectableCell(
        selectKey: 'row-select:row-staged:${binding.path}',
        child: echoCell,
      );
    }
    if (binding.absent && binding.node != null && !binding.isContainer) {
      // The absent-keys view row (the 3b mount point): slice 3c
      // turned the placeholder into the real create command.
      // An ENABLED chip opens the inline add form
      // (`add /obj/key` at the row's own pointer); where the
      // hints refuse the create (read-only / const / no
      // write permission) the chip stays DISABLED — the row
      // never offers a command the position does not take.
      // ui-5: the absent row's line is read-only
      // display text (the "not set" caption), so it is
      // one selectable cell. Both branches below put it FIRST in
      // their `Wrap`, so the cell covers the create affordance too —
      // the chip is the deeper recognizer and keeps its tap.
      final value = _AisetSelectableCell(
          selectKey: 'row-select:row-value:${binding.path}',
          child: Text(
              _renderLeafValue(chrome, binding,
                  valuesAsText: controller.valuesAsText),
              key: ValueKey<String>('row-value:${binding.path}'),
              // S4f: an absent declared key has no value, so its line
              // is a secondary caption rather than primary field text.
              style: paint.typography.caption
                  .merge(TextStyle(color: paint.secondaryText))));
      if (!canAddChild) {
        return Wrap(
          spacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            value,
            _ChipBox(
              label: chrome.actionAddDisabled,
              foreground: paint.disabledText,
              keyName: 'row-add:${binding.path}',
              disabled: true,
              hint: chrome.hintCreate,
            ),
          ],
        );
      }
      return Wrap(
        spacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          value,
          _TapArea(
            keyName: 'row-add:${binding.path}',
            hint: chrome.hintCreate,
            onTap: onAddStart,
            child: _ChipBox(
              label: chrome.actionAddDisabled,
              foreground: paint.primaryText,
              keyName: 'row-add-label:${binding.path}',
            ),
          ),
        ],
      );
    }
    // S4f: the value line names its role and its shape. A leaf that
    // carries a value is PRIMARY text (`fieldText`); an
    // explicit-null leaf has nothing to read and stays
    // the secondary line, exactly as the row tree's two
    // roles divide. The `field` shape gives both a
    // concrete size so the ambient 48 px fallback can never
    // reach the painted line.
    final valueText = Text(
      _renderLeafValue(chrome, binding, valuesAsText: controller.valuesAsText),
      key: ValueKey<String>('row-value:${binding.path}'),
      style: paint.typography.field.merge(TextStyle(
          color: _opensScalarEditor() &&
                  binding.leafState != _LeafState.explicitNull
              ? paint.primaryText
              : paint.secondaryText)),
      overflow: TextOverflow.ellipsis,
    );
    // ui-5 (report2/AISET-7): THE value cell of the report's
    // repro ("drag across a key or value, for example
    // `width_percent` or `100`"). The region is the OUTERMOST
    // wrapper of the cell — around the `_TapArea`, never inside
    // it — because the arena hands a click to its FIRST
    // (deepest) member: wrapping the inner `Text` instead would put
    // the selection recognizer below the edit command and the row
    // would stop opening its editor. UI5SEL-04 pins that, and
    // its mutation is exactly that wrong nesting.
    final Widget valueCell = _opensScalarEditor()
        ? _TapArea(
            keyName: 'row-edit:${binding.path}',
            hint: '${chrome.editorHint}: ${binding.path}',
            onTap: onEdit,
            child: valueText,
          )
        // A non-editable row taps into NOTHING (the indicator chips
        // state the reason: read-only / const / protected /
        // not-editable below). It is still read-only
        // DISPLAY text, so it is still a selectable cell.
        : valueText;
    return _AisetSelectableCell(
      selectKey: 'row-select:row-value:${binding.path}',
      child: valueCell,
    );
  }

  /// Whether this row's leaf opens the inline scalar editor:
  /// the controller's render hint says editable AND the position
  /// carries a scalar the editor can present. Containers
  /// (structural editing), unions and `any` (the shape
  /// chooser) never open it this slice, and an
  /// undeclared position has no scalar vocabulary — `drop` is
  /// its command, and commands are 3c. A placeholder value is
  /// edited as its `${VAR}` TOKEN (the stored view),
  /// never as its resolved value (amendment 15).
  bool _opensScalarEditor() {
    if (binding.isContainer || binding.secretHiddenHere) {
      return false;
    }
    final node = binding.node;
    if (node == null) return false;
    if (node.secret && !controller.principal.has(AisetPermission.readSecret)) return false;
    return controller.canEdit(binding.path);
  }

  /// Groups the localized type, constraints and current state after the value.
  ///
  /// `proposal_1.md` VISUAL row 2 splits this group in two:
  ///  * the TECHNICAL label — `row-type:<pointer>` — belongs to the
  ///    technical-details disclosure and renders ONLY while
  ///    [showTechnicalDetails] is set, exactly like `row-key:<pointer>`;
  ///  * the SECURITY / STATE indicators — `chip-required`, `chip-const`,
  ///    `chip-readonly`, `chip-secret`, `chip-noteditable`, `chip-pending`,
  ///    `chip-invalid` — are NEVER part of the details and render
  ///    whatever the disclosure says: collapsing the details may hide a
  ///    key or a type, it may not hide that a value is secret,
  ///    read-only, pending or invalid.
  ///
  /// With nothing left to show the group renders NO CHILD AT
  /// ALL rather than a `SizedBox.shrink()`, and the reason is now
  /// load-bearing twice over: an empty "quiet chip group" would be
  /// a stray painted surface, and — since ui-6/D2 made the
  /// content-to-cluster inset an asserted token — a zero-size
  /// PLACEHOLDER is still a part of the value group's `Wrap`,
  /// which charges its `spacing` once per adjacent pair on a
  /// run. Keeping it made the gap between a row's text and its
  /// affordances two chip gaps (measured 12 px against the
  /// 6 px token), so the group has to be absent, not empty.
  Widget? _metadata(AppLocalizations chrome, AisetPaint paint) {
    final node = binding.node;
    Widget label(String id, String text, [Color? color]) => Semantics(
          key: ValueKey<String>('$id:${binding.path}'),
          container: true,
          child: Text(text, style: paint.typography.label.merge(
              TextStyle(color: color ?? paint.secondaryText))),
        );
    final labels = <Widget>[
      if (showTechnicalDetails) label('row-type', _typeLabel(binding, chrome)),
      if (node != null && node.required) label('chip-required', chrome.indicatorRequired),
      if (node != null && node.hasConst) label('chip-const', chrome.indicatorConst),
      if (node != null && node.readOnly && !node.hasConst)
        label('chip-readonly', chrome.indicatorReadOnly),
      if (node != null && node.secret) label('chip-secret', chrome.indicatorSecret),
      if (!_opensScalarEditor() &&
          !binding.isContainer &&
          !binding.secretHiddenHere &&
          node != null &&
          !node.readOnly &&
          !node.hasConst &&
          !node.secret &&
          binding.path.isNotEmpty)
        label('chip-noteditable', chrome.reasonNotEditable),
      if (structuralStaged) label('chip-pending', chrome.badgePending),
      if (binding.invalidOnDisk) label('chip-invalid', chrome.indicatorInvalid, paint.error),
    ];
    // NO LABELS, NO CHILD. A `SizedBox.shrink()` here would
    // still be a PART of the value group's `Wrap`, and a `Wrap`
    // charges its `spacing` for every pair of parts on a run — so an
    // invisible placeholder silently turns the ONE
    // `spacing.chipGap` between the row's text and its affordance
    // cluster into two (measured 12 px where the token is 6).
    // ui-6/D2 makes that gap an asserted token, so it has to be exact.
    if (labels.isEmpty) return null;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: paint.scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(paint.radii.chip),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
            horizontal: paint.spacing.chipPadding, vertical: paint.spacing.micro),
        child: Wrap(
            spacing: paint.spacing.chipGap, runSpacing: paint.spacing.formGap,
            children: labels),
      ),
    );
  }

  /// The per-path validation chip (rule + the core's own
  /// message; an issue never contains a configured value).
  Widget _errorChip(AisetIssue issue, AisetPaint paint) {
    return Padding(
      padding: EdgeInsets.only(top: paint.spacing.formGap),
      // ui-5: a validation message is the text a user
      // pastes into a report, so it is a display cell too.
      child: _AisetSelectableCell(
        selectKey:
            'row-select:row-error:${binding.path}:${issue.rule}',
        child: Text(
          '${issue.rule}: ${issue.message}',
          key: ValueKey<String>('row-error:${binding.path}:${issue.rule}'),
          style: paint.typography.caption
              .merge(TextStyle(color: paint.error)),
        ),
      ),
    );
  }
}

// -- title/text resolution ------------------------------------------------------

/// The name lines of one row as the SHARED name column sees them: the
/// resolved title and, ONLY while the global technical-details disclosure
/// paints it, the stored key — the same condition [_NodeRow._keyText]
/// applies, so the column is measured from what is
/// actually painted. Opening the disclosure therefore
/// RE-MEASURES the column (a key line is a caption-shaped
/// line that may be wider than the title it sits under);
/// collapsing it narrows the column again.
List<String?> _aiseizedNameLines(
  AisetEditorController controller,
  _NodeBinding row,
  bool showTechnicalDetails,
  AppLocalizations chrome,
) {
  final title = _resolvedTitle(controller, row, chrome);
  final key =
      showTechnicalDetails && row.key.isNotEmpty && row.key != title
          ? row.key
          : null;
  return <String?>[title, key];
}


/// The row description line, or `null` when the node
/// declares none: the descriptor `description` resolved for the
/// controller's locale/translator (`SPEC_.md` amendments 41/46
/// and the amendment 42 contextual-mini-help channel — the
/// descriptor's own text is content, not chrome).
String? _resolvedDescription(AisetEditorController controller, _NodeBinding row) {
  final text = row.node?.description;
  if (text == null) return null;
  final resolved = text.resolve(language: controller.locale, translator: controller.translator);
  return resolved.isEmpty ? null : resolved;
}

/// The row title: the descriptor `title` resolved for the
/// controller's locale and translator (`SPEC_.md` amendments
/// 41/46 — the same plumbing the controller's search rows use),
/// then the descriptor label, then the pointer token, then the root
/// chrome label.
String _resolvedTitle(
    AisetEditorController controller, _NodeBinding row,
    AppLocalizations chrome) {
  final node = row.node;
  final title = node?.title;
  if (title != null) {
    return title.resolve(language: controller.locale, translator: controller.translator);
  }
  final label = node?.label;
  if (label != null && label.isNotEmpty) return label;
  if (row.key.isNotEmpty) return row.key;
  return chrome.labelRoot;
}

/// The type chip: the semantic type the row dispatches
/// on (the renderer-selection vocabulary of amendment 17 — the
/// enum variant wins over the plain scalar when the node declares
/// one).
String _typeLabel(_NodeBinding row, AppLocalizations chrome) {
  final node = row.node;
  if (node == null) return chrome.typeUnknown;
  if (node.enumValues != null && node.enumValues!.isNotEmpty) {
    return chrome.typeEnum;
  }
  return switch (node.type) {
    'string' => chrome.typeString,
    'int' => chrome.typeInt,
    'number' => chrome.typeNumber,
    'bool' => chrome.typeBool,
    'object' => chrome.typeObject,
    'array' => chrome.typeArray,
    'union' => chrome.typeUnion,
    'any' => chrome.typeAny,
    'null' => chrome.typeNull,
    _ => node.type,
  };
}

// -- per-cell selection (report2/AISET-7) ---------------------------------------

/// The alpha of the pointer-selection highlight of a read-only display
/// cell (`local_aiset_bug_report2.md` AISET-7).
///
/// It is `paint.accent` at this alpha rather than the framework's
/// `DefaultSelectionStyle.defaultColor` (a fixed semi-transparent grey):
/// a selection the reader cannot see is not an affordance, and the grey is
/// nearly invisible on the shipped dark surface. `accent` is the role this
/// file already uses for "the pointer is doing something here"
/// (`_kAisetToggleFillAlpha` is the same idea for the toggle circle),
/// so no palette entry and no theme token is invented for it.
const double _kAisetSelectionTintAlpha = 0.3;

/// One read-only DISPLAY cell of a row, made selectable with a pointer
/// (`local_aiset_bug_report2.md` AISET-7: "read-only technical text in the tree
/// can be selected and copied, so a user can paste a key path or value
/// into a report or a search").
///
/// [child] is the cell's OWN subtree and keeps its own key
/// (`row-title:`, `row-value:`, `row-key:`, …): [selectKey] labels only the
/// region's focus node in the framework's debug output and is never
/// user-facing. Nothing here adds a visible control, a string or a
/// semantics node, which is what keeps the ARB/golden/getter
/// parity untouched.
///
/// The four properties this wrapper has to hold AT ONCE, each pinned by
/// the `UI5SEL:` group of `test/editor_tree_rendering_test.dart`
/// (and the first of them by the painted-text barrier
/// `test/theme_painted_text_test.dart` and
/// `test/theme_resolver_test.dart`):
///
///  * DRAG TO SELECT. `SelectableRegion` installs its own recognizers AND is
///    its own `SelectionRegistrar`: its build wraps the child in
///    `SelectionContainer(registrar: this, delegate: …)`, so no ancestor
///    `SelectionArea` is required — which is exactly the report's point
///    ("a host cannot compensate with one `SelectionArea` around the
///    editor … selection must be applied per read-only cell"), and why
///    this is a per-cell wrapper and not a tree-wide one.
///  * THE CELL'S TEXT STAYS THE TEXT THE BARRIERS READ. A `Text` that
///    FINDS a live `SelectionContainer` above it renders its line through
///    the framework's SELECTABLE branch, whose outermost node is a
///    `MouseRegion` (the text cursor affordance), and the paragraph
///    moves below it. `Element.renderObject` walks DOWN to the FIRST
///    render object, so a keyed cell would answer `RenderMouseRegion`
///    instead of its `RenderParagraph`: the barrier's
///    `renderObject<RenderParagraph>(key('row-title:…'))` cast throws and
///    `tester.getSemantics(…)` resolves to an ANCESTOR node instead of the
///    line's own accessible name. So the region's scope is
///    BLANKED for the cell subtree by [_AisetCellSelectability] and the
///    cell's own paragraph is registered with the region
///    explicitly — which is precisely what
///    `RichText(selectionRegistrar: …)` does, done one level up
///    because the keyed widget has to stay a plain `Text`.
///  * NO TAB STOP. A region is focusable because every selection gesture
///    starts with `focusNode.requestFocus()` (that is what makes
///    tap-outside-to-clear work), so a bare region adds one traversal
///    stop per cell and breaks report2/AISET-9's pinned chrome-only Tab
///    walk. The caller-owned `FocusNode(skipTraversal: true)` removes the
///    stop and keeps the selection: `skipTraversal` says "the walk
///    does not stop HERE", never "this node may not be focused".
///  * THE CELL'S OWN GESTURES STILL WIN. The region is therefore the
///    OUTERMOST recognizer of a cell — around the `_TapArea`, not inside
///    it. `GestureBinding` dispatches a pointer-down along the hit-test path
///    from the hit target OUTWARD and the arena hands victory to its
///    FIRST member, so the deeper (inner) recognizers of the cell are added
///    before the region's and keep their behavior: a click still opens
///    the inline editor, a held press still raises the §40 help bubble, a
///    touch drag still scrolls the tree (the region's touch
///    recognizer is horizontal-only precisely so that it cannot fight an
///    ancestor viewport).
///
/// Why a `StatefulWidget`: the node in point 3 must be SUPPLIED (a
/// region that owns its own node owns a
/// traversal-eligible one), and a supplied node needs a lifetime.
/// One node per cell, created in `initState` and disposed with the cell
/// state: the rows are built from a `Column` inside one
/// `SingleChildScrollView` with stable `ValueKey('node-row:…')`
/// identities, so a row that stays on stage keeps its state and its node,
/// and a row that leaves the viewport is disposed with it. Rebuilding
/// the row (a stage, a reveal, an expansion) reuses the SAME
/// state — `FocusNode` is not part of the widget's `canUpdate`
/// comparison — so no drag in progress can lose its node to a
/// rebuild.
class _AisetSelectableCell extends StatefulWidget {
  const _AisetSelectableCell({
    required this.selectKey,
    required this.child,
  });

  /// The debug label of this cell's focus node; names the cell and its
  /// pointer (`row-select:row-value:/ui/volume`).
  final String selectKey;

  final Widget child;

  @override
  State<_AisetSelectableCell> createState() =>
      _AisetSelectableCellState();
}

class _AisetSelectableCellState extends State<_AisetSelectableCell> {
  /// The selection controls `SelectableRegion` requires:
  /// the SDK's own "no controls" instance.
  ///
  /// The choice is load-bearing in both directions, against the
  /// region's `_showToolbar` (`selectable_region.dart:1386`):
  ///
  ///  * a controls object that MIXES IN `TextSelectionHandleControls` routes
  ///    the region into its `widget.contextMenuBuilder!(…)` branch, and this
  ///    library passes no `contextMenuBuilder` — a touch long-press ending on
  ///    a cell would throw on that null assertion. A custom
  ///    `EmptyTextSelectionControls with TextSelectionHandleControls`
  ///    therefore looked tidy and is WRONG;
  ///  * `EmptyTextSelectionControls` does not mix it in, so the region takes
  ///    the plain `SelectionOverlay.showToolbar()` branch whose entry is built
  ///    by this object's `buildToolbar` — `const SizedBox.shrink()`.
  ///    Handles likewise: `buildHandle` returns an empty box and
  ///    `getHandleSize` returns zero, so the entries the region may
  ///    insert carry no painted surface.
  ///
  /// So per-cell selection is deliberately a POINTER capability with
  /// no floating chrome of its own: drag to highlight, Ctrl/Cmd+C to
  /// copy (the region's own `CopySelectionTextIntent` action). The
  /// product's visible "take this text out" affordance remains the §3 copy
  /// button on the large text surfaces; a per-cell toolbar would be
  /// new chrome this round does not own, and the ARB/golden/getter parity
  /// is pinned at 261.
  ///
  /// The SDK calls this instance "a placeholder … not practical for
  /// production" — and says it of a class whose only promise is that it
  /// offers NO way to ACT on a selection. That is exactly why the
  /// quote does not condemn this use: acting on a cell's
  /// selection here is the copy KEY, which the region wires by itself,
  /// and the product's visible copy command is §3's button. A
  /// hand-written subclass would reproduce the same three empty builders
  /// plus an empty toolbar, and the base class's `buildToolbar` is itself a
  /// deprecated member — the SDK's own no-chrome instance is the
  /// non-deprecated way to say "paint nothing".
  static final TextSelectionControls _noChrome =
      emptyTextSelectionControls;

  late final FocusNode _node =
      FocusNode(skipTraversal: true, debugLabel: widget.selectKey);

  @override
  void dispose() {
    _node.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final paint = AisetPaint.of(context);
    return SelectableRegion(
      focusNode: _node,
      selectionControls: _noChrome,
      // The `Builder` reads the region's OWN registrar — the region
      // publishes it as the selection scope of its child — and hands it to
      // [_AisetCellSelectability] before the scope is blanked for the cell.
      child: Builder(
        builder: (BuildContext scope) => _AisetCellSelectability(
          registrar: SelectionContainer.maybeOf(scope),
          child: DefaultSelectionStyle.merge(
            selectionColor:
                paint.accent.withValues(alpha: _kAisetSelectionTintAlpha),
            child: SelectionContainer.disabled(child: widget.child),
          ),
        ),
      ),
    );
  }
}

/// Binds the paragraphs of one [_AisetSelectableCell] to that cell's
/// [SelectionRegistrar] WITHOUT letting the framework's selection scope reach
/// the cell's `Text` widgets.
///
/// Why the indirection exists. `SelectableRegion` publishes a live
/// `SelectionContainer` scope over its child, and a `Text` that
/// FINDS such a scope renders its line through the framework's SELECTABLE
/// branch — `MouseRegion(cursor: text)` above a `_SelectableTextContainer`
/// above the paragraph. `Element.renderObject` walks DOWN to the FIRST
/// render object below the element, so a keyed cell would answer
/// `RenderMouseRegion` where every painted-text barrier and the §5 landmark
/// pin read a `RenderParagraph` (and
/// `tester.getSemantics` starts at that render object and walks up,
/// so it would report an ANCESTOR node instead of the line's own
/// accessible name). Both are committed invariants
/// (`test/theme_painted_text_test.dart`, `test/theme_resolver_test.dart`,
/// `test/shell_theme_test.dart`, `test/editor_form_layout_test.dart`
/// FORM-02), so the cell's `Text` must stay on the PLAIN branch.
///
/// So this widget does two things and nothing else:
///
///  * its child subtree sits under `SelectionContainer.disabled`, the
///    framework's own "no selection here" scope, which is what puts
///    the cell's `Text` back on the plain `RichText` branch;
///  * it then registers the paragraphs of that subtree with the
///    region's registrar itself, through the public
///    `RenderParagraph.registrar` setter — which is exactly what
///    `RichText(selectionRegistrar: …)` does on the selectable branch, done
///    one level up so the keyed widget can remain a plain `Text`.
///
/// The registration is re-asserted after every frame this cell builds
/// in, because `RichText.updateRenderObject` assigns
/// `registrar = selectionRegistrar` (null on the plain branch) on every
/// rebuild of the line: without the re-assert a stage, a reveal or
/// an expansion would silently switch the cell's text off. The re-assert
/// is idempotent — the framework's own setter returns immediately when
/// the value is unchanged — so a settled tree does no work and schedules
/// no further frame. Disposal needs no counterpart:
/// `RenderParagraph.dispose` removes its own fragments from its
/// registrar.
class _AisetCellSelectability extends StatefulWidget {
  const _AisetCellSelectability({
    required this.registrar,
    required this.child,
  });

  /// The cell's [SelectableRegion] registrar, or `null` when the
  /// region published no scope (then nothing is bound).
  final SelectionRegistrar? registrar;

  final Widget child;

  @override
  State<_AisetCellSelectability> createState() =>
      _AisetCellSelectabilityState();
}

class _AisetCellSelectabilityState extends State<_AisetCellSelectability> {
  @override
  void initState() {
    super.initState();
    _bindAfterFrame();
  }

  @override
  void didUpdateWidget(_AisetCellSelectability oldWidget) {
    super.didUpdateWidget(oldWidget);
    _bindAfterFrame();
  }

  /// Binds once the frame is laid out: a paragraph registers its
  /// fragments when the registrar is set, and the region's own
  /// delegate folds new selectables in at the end of the frame — the same
  /// rhythm the framework uses for a `Text` on the selectable branch.
  void _bindAfterFrame() {
    if (widget.registrar == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => _bind());
  }

  void _bind() {
    final SelectionRegistrar? registrar = widget.registrar;
    if (registrar == null || !mounted) return;
    void visit(Element element) {
      // Only a `RenderObjectElement` owns the render object
      // `Element.renderObject` reports for it; for a component element that
      // getter walks DOWN, so testing it unfiltered would re-visit the
      // same paragraph once per ancestor.
      if (element is RenderObjectElement) {
        final paragraph = element.renderObject;
        if (paragraph is RenderParagraph &&
            paragraph.registrar != registrar) {
          paragraph.registrar = registrar;
        }
      }
      // Never prune: a cell wraps a `Wrap` or a `Row` with several
      // lines, and each of them has to be bound.
      element.visitChildren(visit);
    }

    (context as Element).visitChildren(visit);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

// -- small leaf widgets ---------------------------------------------------------

/// The row's title line, and `proposal_ui_update1.md` §5's
/// help presentation of the descriptor `description`.
///
/// It is a widget rather than a parameter of
/// [_NodeRow._titleText] because [AisetChromeTip.attach] needs a
/// `BuildContext`, and threading one through
/// `_firstLine`/`_titleAndValue`/`_nameColumn`/`_flow` would have
/// re-touched five signatures this round has no reason to
/// change. A `StatelessWidget` reads its own context, costs nothing
/// unattached, and keeps the change local to the title.
///
/// Exactly three shapes are possible, and each is deliberate:
///
///  * no `help` (a node that declares no `description`, or an
///    empty one) → the shipped subtree, byte for byte. This is the
///    overwhelming majority of rows and the reason the delivered
///    title/ALIGN/header pins were not re-measured for a new
///    element;
///  * `help` on an ORDINARY row → the same `Text`, wrapped in the
///    tip trigger. `Text` is not an interactive control, so §40's
///    "every interactive control" clause does not reach
///    it; what §5 asks for is the descriptor reference on
///    long-press/hover, and this is that. The `Semantics` tree does
///    not gain a labelled node from the wrapper (the trigger is
///    `excludeFromSemantics` and the bubble is `ExcludeSemantics`), and
///    the visible `row-title:<pointer>` line stays the only
///    place the title is painted;
///  * `help` on a SECTION HEADER row → the tip goes on the
///    `Semantics(header: …)` wrapper rather than inside it. The
///    landmark and its accessible name must stay the node a
///    reader reaches, so the ordering of the two wrappers is load-bearing
///    and `editor_form_layout_tb_test`'s `isHeader` assertion
///    keeps passing unchanged.
class _RowTitle extends StatelessWidget {
  const _RowTitle({
    required this.title,
    required this.paint,
    required this.path,
    required this.asSectionHeader,
    required this.help,
  });

  final String title;
  final AisetPaint paint;

  /// The row's pointer, for the shipped `row-title:` key.
  final String path;

  /// Whether this row is the top-level container header (§5).
  final bool asSectionHeader;

  /// The descriptor `description` resolved for the controller's
  /// locale/translator, or `null` when the node declares none.
  final String? help;

  @override
  Widget build(BuildContext context) {
    final text = Text(
      title,
      key: ValueKey<String>('row-title:$path'),
      style: paint.typography.title
          .merge(TextStyle(color: paint.primaryText)),
    );
    final Widget titled = asSectionHeader
        ? Semantics(
            header: true,
            label: title,
            excludeSemantics: true,
            child: text,
          )
        : text;
    // ui-5 (report2/AISET-7): the title is read-only DISPLAY text, so it
    // is one selectable cell. The region goes OUTSIDE the §40 tip on
    // purpose (the doc here names the tip as the outermost wrapper
    // today): a tip trigger that sits INSIDE the region is the deeper
    // recognizer, so a held press keeps raising the help bubble
    // (`editor_chrome_tooltip_test` HLP-02/HLP-10) while a
    // mouse drag still selects the title.
    return _AisetSelectableCell(
      selectKey: 'row-select:row-title:$path',
      child: AisetChromeTip.attach(
        context,
        tip: help,
        debugName: 'row-title:$path',
        child: titled,
      ),
    );
  }
}

/// A bordered chip label. Colors are decorative; the text
/// carries the meaning (amendment 40's rule). [disabled] marks
/// a placeholder affordance in the semantics tree. [hint] is the
/// amendment-40 control hint (`SPEC_.md` amendment 40: every
/// interactive control carries one); it defaults to [label] so a
/// plain indicator chip still publishes an accessible name.
class _ChipBox extends StatelessWidget {
  const _ChipBox({
    required this.label,
    required this.foreground,
    required this.keyName,
    this.disabled = false,
    this.hint,
  });

  final String label;
  final Color foreground;
  final String keyName;
  final bool disabled;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final paint = AisetPaint.of(context);
    final chip = DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(
            color:
                disabled ? paint.disabledText : paint.border),
        borderRadius: BorderRadius.circular(paint.radii.chip),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
            horizontal: paint.spacing.chipPadding,
            vertical: paint.spacing.micro),
        child: Text(
          label,
          style:
              paint.typography.label.merge(TextStyle(color: foreground)),
        ),
      ),
    );
    // §40's help presentation for a chip that carries a
    // hint of its own. Two branches, and neither is an
    // accident:
    //
    //  * a chip INSIDE a [_TapArea] (every row action chip, the
    //    reveal chip) shows nothing HERE, because the
    //    outer control already owns this pointer's help and publishes
    //    the descriptive hint as its label — `AisetChromeTip`
    //    declines the inner wrapper, so one hover never stacks two
    //    bubbles;
    //  * a chip with NO hint is a STATE READOUT, not an
    //    interactive control (the severity, type, fix-class and
    //    pending indicators). §40 asks a tooltip of
    //    every INTERACTIVE control, and these carry no
    //    callback at all; their text is already the visible
    //    label. Painting the label back at the user as a tooltip would
    //    add no information, so it is not done.
    //    `hint == null` therefore means "no bubble", which is
    //    also `AisetChromeTip`'s contract.
    return AisetChromeTip.attach(
      context,
      tip: hint,
      debugName: keyName,
      child: Semantics(
        key: ValueKey<String>(keyName),
        label: hint ?? label,
        button: true,
        enabled: !disabled,
        child: chip,
      ),
    );
  }
}

/// The keyboard activation of a widgets-layer control: `Enter`,
/// numpad `Enter` and `Space` fire the same callback a
/// tap fires (`proposal_1.md` VISUAL row 2's "keyboard-editable"
/// half — a control that only answers to a pointer is not
/// editable from a keyboard).
///
/// A `Focus.onKeyEvent` handler rather than a Material
/// `ButtonStyle`: this library renders with widgets-layer primitives
/// only (`SPEC.md` amendment 17).
///
/// Only a `KeyDownEvent` activates, which is also what keeps a
/// held key from firing the command once per auto-repeat — the
/// framework delivers repeats as a separate `KeyRepeatEvent`.
///
/// The return value matters: `handled` stops the event before the
/// ambient `Shortcuts`, so a `Space` keyDown can neither
/// scroll the viewport nor be activated twice by a
/// framework `Action<ActivateIntent>` on the same node.
/// Anything else is `ignored`, so Tab/arrow traversal and
/// every other binding keeps working.
KeyEventResult _activateOnKey(FocusNode node, KeyEvent event, VoidCallback? onTap) {
  if (onTap == null) return KeyEventResult.ignored;
  if (event is! KeyDownEvent) return KeyEventResult.ignored;
  final key = event.logicalKey;
  if (key != LogicalKeyboardKey.enter &&
      key != LogicalKeyboardKey.numpadEnter &&
      key != LogicalKeyboardKey.space) {
    return KeyEventResult.ignored;
  }
  onTap();
  return KeyEventResult.handled;
}

/// The focus ring of every focusable control in this file: an outline
/// AROUND the control's own box, while and only while the control holds
/// the focus.
///
/// NO new palette color and NO new palette width — the ring is 2 px of
/// `paint.accent`, which is the role amendment 47 reserves for
/// "the interactive affordance color" and the SAME
/// emphasis width `proposal_1.md` VISUAL row 1 gave the primary
/// toolbar action (`editor_toolbar.dart` draws the primary
/// command at width 2 and everything else at 1). The shipped hairline
/// token (`radii.borderWidth` = 0.5) is far too quiet for a
/// focus indicator, so the width is the one existing
/// emphasis value rather than a new number.
const double _kAisetFocusRingWidth = 2.0;

BoxDecoration _focusRingDecoration(AisetPaint paint, double radius) =>
    BoxDecoration(
      border: Border.all(color: paint.accent, width: _kAisetFocusRingWidth),
      borderRadius: BorderRadius.circular(radius),
    );

/// The visual half of the focus ring: [child] with
/// [_focusRingDecoration] drawn AROUND it while [focused]
/// is true.
///
/// The ring is a `Stack` whose only non-positioned child is
/// [child], plus one `Positioned` ring inset by the NEGATIVE ring
/// width, with `Clip.none`. That is what makes the ring
/// FREE to the layout: the control's box, its hit area, the
/// gap to its neighbours and every painted edge stay
/// byte-identical whether or not the ring shows, so focusing a chip
/// cannot disturb the geometry the ALIGN barrier measures
/// (`proposal_1.md` 119-121: "changing density or opening details
/// must not reset the draft or focus" — and, by the same reading, must
/// not move it either). The ring therefore paints into the
/// row's existing `spacing.chipGap` slack rather than into the
/// control.
///
/// UNFOCUSED the widget returns [child] UNWRAPPED: the
/// editor's paint barrier reads "exactly one `DecoratedBox` under
/// this control's key", so an always-present ring
/// box would be a second painted decoration invented
/// purely for bookkeeping.
class _FocusRing extends StatelessWidget {
  const _FocusRing({
    required this.focused,
    required this.radius,
    required this.child,
  });

  final bool focused;
  final double radius;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!focused) return child;
    final paint = AisetPaint.of(context);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          left: -_kAisetFocusRingWidth,
          top: -_kAisetFocusRingWidth,
          right: -_kAisetFocusRingWidth,
          bottom: -_kAisetFocusRingWidth,
          child: IgnorePointer(
            // The ring is paint only: it must not extend the
            // control's hit area or steal a tap.
            child: DecoratedBox(
              decoration: _focusRingDecoration(paint, radius),
            ),
          ),
        ),
        child,
      ],
    );
  }
}

/// The widgets-layer tap target every interactive row piece
/// uses: a mouse cursor hint, a hit-test
/// that covers the whole child, the
/// amendment 40 hint published to the semantics tree
/// (long-press on touch, hover on pointer — the
/// tooltip WIDGET needs an Overlay and arrives with
/// the 3e shell work; the semantics label is the accessible
/// hint in the embedded minimum), and — since
/// `proposal_1.md` VISUAL row 2 — a KEYBOARD path: the control
/// takes part in the default focus traversal, answers `Enter`
/// and `Space` with the same command a tap fires, and shows a
/// focus ring while it holds the focus.
///
/// Row 1a made a bool/enum's labeled chips its ONLY input (the
/// raw text field is hidden for a closed set), so the
/// chips are the setting's editor and they must be editable from a keyboard:
/// tap-only was the gap this closes.
///
/// `SPEC.md` §40's presentation half (the `TODO(l10n-hints)` this
/// paragraph replaces) landed in `ui-r2c`: [widget.hint] is the ONE
/// hint expression this control publishes to semantics AND the
/// text `AisetChromeTip` presents on pointer-enter and on long
/// press. Because it is the same expression, not a second copy,
/// "the tooltip says what the screen reader hears" cannot
/// drift. A control whose hint is empty gets no
/// bubble at all (`AisetChromeTip`'s contract).
class _TapArea extends StatefulWidget {
  const _TapArea({
    required this.keyName,
    required this.hint,
    required this.onTap,
    required this.child,
    this.minHitTarget = Size.zero,
  });

  final String keyName;
  final String hint;
  final VoidCallback onTap;
  final Widget child;

  /// The smallest HIT BOX this control answers taps inside
  /// (`local_aiset_bug_report2.md` AISET-8). [Size.zero] (the
  /// default) keeps the control exactly as painted; a
  /// control whose paint is smaller than a thumb
  /// passes e.g. `Size.square(_kAisetMinTouchTarget)` and gets the
  /// difference as TRANSPARENT space around its centred child.
  final Size minHitTarget;

  @override
  State<_TapArea> createState() => _TapAreaState();
}

class _TapAreaState extends State<_TapArea> {
  /// The control's OWN focus node: the ring follows it, and it is
  /// disposed with the control.
  late final FocusNode _focusNode;

  /// Whether [_focusNode] (or a descendant) holds the focus right
  /// now — the only thing that makes a ring get painted.
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    _focusNode = FocusNode(debugLabel: widget.keyName);
  }

  @override
  void didUpdateWidget(_TapArea oldWidget) {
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
    // §40's help presentation, OUTSIDE everything the shipped
    // control already owns: the wrapper adds no box, no
    // semantics node and no arena claim, so the cursor, the focus ring,
    // the traversal stop and the tap all stay exactly as
    // the ui-1/row-2b/alignment grids measure them.
    return AisetChromeTip.attach(
      context,
      tip: widget.hint,
      debugName: widget.keyName,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: Focus(
          focusNode: _focusNode,
          // `canRequestFocus` and `skipTraversal` keep their defaults:
          // the control IS in the traversal order. (Passing
          // `canRequestFocus: true` explicitly would be the
          // analyzer's `avoid_redundant_argument_values` info.)
          onFocusChange: (hasFocus) {
            if (!mounted) return;
            // The focus change is only a paint change: a rebuild
            // must not fire a callback the user did not ask for.
            setState(() => _focused = hasFocus);
          },
          onKeyEvent: (node, event) =>
              _activateOnKey(node, event, widget.onTap),
          child: GestureDetector(
            // `opaque` is what makes an ENLARGED hit box real rather
            // than cosmetic: the transparent margin around a small
            // painted control has no child to take the tap, so without
            // this the box would grow and the taps would not.
            behavior: HitTestBehavior.opaque,
            onTap: widget.onTap,
            child: Semantics(
              button: true,
              label: widget.hint,
              child: KeyedSubtree(
                key: ValueKey<String>(widget.keyName),
                // The KEYED box is the control's HIT box: it is
                // the node the tests tap and the geometry
                // readers measure, so the AISET-8 minimum is applied
                // HERE, above the ring and the paint, and the opaque
                // `GestureDetector` above makes the whole grown
                // box answer taps. `_FocusRing` keeps its `Positioned`
                // inset on the child, so the RING still follows the
                // painted chip, not the transparent margin.
                child: _MinHitTarget(
                  minSize: widget.minHitTarget,
                  child: _FocusRing(
                    focused: _focused,
                    radius: paint.radii.chip,
                    child: widget.child,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The minimum HIT BOX of a control whose paint is smaller than a
/// thumb ([_TapArea.minHitTarget], `local_aiset_bug_report2.md`
/// AISET-8).
///
/// The box is `max(child, [minSize])` with [child] laid out
/// at its OWN size and centred, so the painted chip keeps
/// the size its density tokens give it and only the
/// transparent tappable area grows. Growing IN FLOW (rather than
/// overflowing an ancestor) is the only shape that works: every
/// `RenderBox.hitTest` on the way down gates on its
/// own `size`, so a 44 px box that merely OVERFLOWED a
/// 26 px slot would report 44 to `getSize` while taps outside
/// the 26 px still fell through to whatever is behind the row — a hit
/// rect that exists on paper only. (Verified directly: with an
/// `OverflowBox` all four margin taps miss, with this
/// in-flow box every one of them fires.) This is also the
/// report's own suggested fix, and Material's
/// private `_InputPadding` is the same mechanism.
class _MinHitTarget extends StatelessWidget {
  const _MinHitTarget({required this.minSize, required this.child});

  /// The floor. [Size.zero] (i.e. no requirement) leaves the
  /// child exactly as it would be laid out without this widget.
  final Size minSize;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (minSize.width <= 0 && minSize.height <= 0) return child;
    // A `Column` with `mainAxisSize.min` centred inside
    // the `ConstrainedBox` floor: the child keeps its
    // intrinsic size, the BOX takes the larger of the two.
    return ConstrainedBox(
      constraints: BoxConstraints(minWidth: minSize.width, minHeight: minSize.height),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        // crossAxisAlignment stays the Column default (center) so the
        // painted child is centred in the grown box;
        // mainAxisAlignment.center is NOT the default and is what
        // centres the child on the other axis.
        mainAxisAlignment: MainAxisAlignment.center,
        children: [child],
      ),
    );
  }
}

// -- the inline scalar editor ------------------------------------------------------

/// The round expand/collapse button of `proposal_ui_update1.md`
/// §6. A filled circle (a `DecoratedBox` in the accent role at
/// low alpha, no Material, no new palette entry) with a
/// bold glyph centred on it, followed by the same gap the
/// row previously reserved.
///
/// Total row footprint: `diameter + gap` wide and `diameter`
/// tall. `diameter = toggleSlot − glyphGap` and `gap = glyphGap` in the
/// caller, so the box is exactly `toggleSlot` wide —
/// ALIGN-02's shared leading edge and the ui-2 value-column x are
/// therefore unchanged.
class _ToggleCircle extends StatelessWidget {
  const _ToggleCircle({
    required this.diameter,
    required this.gap,
    required this.fill,
    required this.child,
  });

  /// The painted circle's diameter (equals the glyph's own box).
  final double diameter;

  /// The gap between the circle and the following name column
  /// (`spacing.glyphGap`, the pre-§6 right padding).
  final double gap;

  /// The circle fill color (a `paint` role + alpha; no literals).
  final Color fill;

  /// The glyph text (already styled by the caller).
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: diameter,
          height: diameter,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: fill,
              shape: BoxShape.circle,
            ),
            child: Center(child: child),
          ),
        ),
        SizedBox(width: gap),
      ],
    );
  }
}

/// The inline editor for one typed scalar leaf: a text buffer
/// seeded with the STORED text, commit/cancel buttons, the explicit
/// choice buttons for an enum/bool node, and a
/// buffer formatter for numeric nodes.
///
/// For a node with a CLOSED choice set (a plain bool — including
/// a nullable one, whose raw field never
/// staged `null` either — or a node declaring
/// `enum`) the labeled state chips are
/// the entire input: a labeled switch-like
/// two-state pair for a bool, a labeled selector for an
/// enum. The raw text field and its hint line above
/// it are not rendered (`proposal_1.md` VISUAL row 1). A
/// placeholder (`${VAR}`) value on a bool/
/// enum pointer keeps the field (amendment 15's
/// token-edit rule), and every other open
/// node type (int / string / number /
/// array / object / union / any) keeps
/// the field and the hint line exactly as before. A chip
/// tap only stages its value into the local buffer;
/// the `Stage`/`Cancel` row below is what records or drops the
/// change, and nothing here saves.
///
/// The buffer is local editing state: a controller notification
/// (stage/validate) does NOT rebuild it away — the row keeps the
/// editor open until commit or cancel (`SPEC.md` amendment 17's
/// input preservation; a committed document change swaps the
/// row's binding and the editor closes with the
/// pointer). The commit goes through the controller only.
class _InlineScalarEditor extends StatefulWidget {
  const _InlineScalarEditor({
    required this.binding,
    required this.controller,
    required this.initialText,
    required this.onCommitted,
    required this.onCancel,
  });

  final _NodeBinding binding;
  final AisetEditorController controller;
  final String initialText;
  final Future<void> Function(String text) onCommitted;
  final VoidCallback onCancel;

  @override
  State<_InlineScalarEditor> createState() => _InlineScalarEditorState();
}

class _InlineScalarEditorState extends State<_InlineScalarEditor> {
  late final TextEditingController _text;
  late final FocusNode _focus;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _text = TextEditingController(text: widget.initialText);
    _focus = FocusNode();
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _commit() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.onCommitted(_text.value.text);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _setBuffer(String value) {
    setState(() {
      _text.value = TextEditingValue(
        text: value,
        selection: TextSelection.collapsed(offset: value.length),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final chrome = chromeOf(context);
    final paint = AisetPaint.of(context);
    final node = widget.binding.node;
    final type = node?.type ?? 'any';
    // The labeled state chips of a node with an explicit choice
    // set (a plain bool, a node declaring `enum`) — unchanged
    // vocabulary, unchanged `editor-choice:` keys.
    final choices = _choiceValues(node, chrome);
    // A set is CLOSED when the node declares one (a bool,
    // a node with `enum`) AND the value here is not a
    // placeholder: a `${VAR}` token is edited as its TOKEN text
    // (amendment 15's template/resolved split), so a bool/enum pointer
    // holding one keeps the raw input. Where the set IS closed the
    // chips are the value's whole vocabulary — the editor can
    // only ever stage an in-set literal for such a node
    // (`_scalarSubmission` answers an out-of-set draft with
    // `null`, staging nothing) — so a free-text box
    // would only invite a draft the service then refuses
    // (`proposal_1.md` VISUAL row 1: "expose raw/template input only
    // where applicable"). This covers a NULLABLE bool/enum too:
    // hiding the field takes nothing away (the field
    // never staged `null` either), and the explicit-
    // null LEAF STATE stays distinct on the row itself. Every
    // other node type keeps the field and the hint line above
    // it, exactly as before.
    final closedSet =
        choices != null && widget.binding.leafState != _LeafState.template;
    // The choice the buffer currently selects; `null` (an empty
    // or out-of-set draft, a `${VAR}` token) marks a frame with NOTHING
    // selected rather than rewriting the user's text. In the shipped
    // `en` chrome the bool chip words ARE the JSON literals
    // (`leafTrue` "true" / `leafFalse` "false") and an enum chip word IS
    // the unquoted buffer text, so a plain trimmed match is exact.
    final activeChoice = _activeChoice(_text.value.text, choices);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!closedSet)
          Text(
            '${chrome.editorHint} (${_typeLabel(widget.binding, chrome)})',
            key: ValueKey<String>('editor-hint:${widget.binding.path}'),
            style: paint.typography.label
                .merge(TextStyle(color: paint.secondaryText))),
        if (!closedSet)
          SizedBox(
            width: paint.spacing.fieldWidth,
            height: paint.spacing.fieldHeight,
            child: DecoratedBox(
              decoration: BoxDecoration(
                  border: Border.all(color: paint.border)),
              child: Padding(
                padding: EdgeInsets.symmetric(
                    horizontal: paint.spacing.fieldPadding,
                    vertical: paint.spacing.fieldVertical),
                child: EditableText(
                  key: ValueKey<String>('editor-field:${widget.binding.path}'),
                  controller: _text,
                  focusNode: _focus,
                  style: paint.typography.field
                      .merge(TextStyle(color: paint.primaryText)),
                  cursorColor: paint.primaryText,
                  backgroundCursorColor: paint.border,
                  keyboardType: switch (type) {
                    'int' => const TextInputType.numberWithOptions(signed: true),
                    'number' => const TextInputType.numberWithOptions(signed: true, decimal: true),
                    _ => TextInputType.text,
                  },
                  inputFormatters: switch (type) {
                    'int' => const <TextInputFormatter>[_SignedIntegerBuffer()],
                    'number' => const <TextInputFormatter>[_NumberBuffer()],
                    _ => const <TextInputFormatter>[],
                  },
                ),
              ),
            ),
          ),
        if (choices case final List<String> values)
          Padding(
            padding: EdgeInsets.only(top: paint.spacing.rowGap),
            child: Wrap(
              spacing: 6,
              runSpacing: 2,
              children: [
                for (final choice in values)
                  _TapArea(
                    keyName: 'editor-choice:${widget.binding.path}:$choice',
                    hint: choice,
                    onTap: () => _setBuffer(choice),
                    child: _ChoiceChip(
                      label: choice,
                      keyName:
                          'editor-choice-label:${widget.binding.path}:$choice',
                      active: activeChoice == choice,
                    ),
                  ),
              ],
            ),
          ),
        Padding(
          padding: EdgeInsets.only(top: paint.spacing.rowGap),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _FlatButton(
                label: chrome.actionCommit,
                keyName: 'editor-commit:${widget.binding.path}',
                onTap: _busy ? null : _commit,
              ),
              SizedBox(width: paint.spacing.controlGap),
              _FlatButton(
                label: chrome.actionCancel,
                keyName: 'editor-cancel:${widget.binding.path}',
                onTap: widget.onCancel,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The explicit-choice values of the inline editor: the
/// declared enum values, or the two bool literals (a template
/// node has no closed choice set — its token text is
/// edited directly). `null` renders no choice row.
List<String>? _choiceValues(DescriptorNode? node, AppLocalizations chrome) {
  if (node == null) return null;
  final values = node.enumValues;
  if (values != null && values.isNotEmpty) {
    return [for (final value in values) value is String ? value : '$value'];
  }
  if (node.type == 'bool') {
    return [chrome.leafTrue, chrome.leafFalse];
  }
  return null;
}

/// The choice of [choices] the editor buffer [text] currently
/// selects, or `null` when the draft is empty or outside the set —
/// a frame in which NO state chip is highlighted and the draft is
/// kept verbatim (never rewritten). In the shipped `en` chrome the
/// bool chip words ARE the JSON literals (`leafTrue`/`leafFalse`)
/// and an enum chip word is the unquoted draft text
/// (`_initialBuffer`), so the trimmed comparison is exact; a
/// future localized bool word would change only which chip
/// reads as selected, never what a tap stages.
String? _activeChoice(String text, List<String>? choices) {
  if (choices == null) return null;
  final trimmed = text.trim();
  if (trimmed.isEmpty) return null;
  for (final choice in choices) {
    if (choice == trimmed) return choice;
  }
  return null;
}

/// One labeled state chip of the inline editor — the
/// widgets-layer switch/selector option of `proposal_1.md` VISUAL row 1
/// (no Material `Switch`/`DropdownButton`, amendment 17). The
/// ACTIVE option carries the theme accent as fill and boundary with
/// the on-accent label (`scheme.primary`/`scheme.onPrimary`: the
/// amendment-48.1 projection answers the shipped tokens on a bare
/// tree and the host's own AA-paired roles under a host
/// theme); an inactive option is the outline chip the rest of the
/// editor uses. The label always carries the meaning
/// (amendment 40) and the state is ALSO published as the
/// semantics `selected` flag, so the selection never rests on
/// color alone.
class _ChoiceChip extends StatelessWidget {
  const _ChoiceChip({
    required this.label,
    required this.keyName,
    required this.active,
  });

  final String label;
  final String keyName;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final paint = AisetPaint.of(context);
    final chip = DecoratedBox(
      decoration: BoxDecoration(
        color: active ? paint.accent : null,
        border: Border.all(color: active ? paint.accent : paint.border),
        borderRadius: BorderRadius.circular(paint.radii.chip),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
            horizontal: paint.spacing.chipPadding,
            vertical: paint.spacing.micro),
        child: Text(
          label,
          style: paint.typography.label.merge(TextStyle(
              color: active
                  ? paint.scheme.onPrimary
                  : paint.secondaryText)),
        ),
      ),
    );
    return Semantics(
      key: ValueKey<String>(keyName),
      label: label,
      button: true,
      enabled: true,
      selected: active,
      child: chip,
    );
  }
}

/// A plain widgets-layer button (no Material leaf
/// control is required to render the editor — amendment 17;
/// disabled = greyed + no callback). [hint] is the
/// amendment-40 control hint published to the semantics tree.
///
/// `proposal_1.md` VISUAL row 2's "keyboard-editable" half: an ENABLED
/// button takes part in the focus traversal, fires on `Enter`/`Space`,
/// and paints a focus ring while it holds the focus. A DISABLED
/// button asks for no focus at all, so the keyboard can
/// never land on a command that has no callback (the same rule
/// the disabled `Semantics` states).
class _FlatButton extends StatefulWidget {
  const _FlatButton({
    required this.label,
    required this.keyName,
    required this.onTap,
    this.hint,
  });

  final String label;
  final String keyName;
  final VoidCallback? onTap;
  final String? hint;

  @override
  State<_FlatButton> createState() => _FlatButtonState();
}

class _FlatButtonState extends State<_FlatButton> {
  late final FocusNode _focusNode;
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    _focusNode = FocusNode(debugLabel: widget.keyName);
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
    final button = DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(
            color: enabled ? paint.border : paint.disabledText),
        borderRadius: BorderRadius.circular(paint.radii.button),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
            horizontal: paint.spacing.buttonGap,
            vertical: paint.spacing.fieldVertical),
        child: Text(
          widget.label,
          style: paint.typography.control.merge(TextStyle(
              color: enabled
                  ? paint.primaryText
                  : paint.disabledText)),
        ),
      ),
    );
    return AisetChromeTip.attach(
      context,
      // The SAME expression the `Semantics` node publishes a few
      // lines below: a button with no dedicated hint
      // resource falls back to its visible label, exactly as its
      // accessible name does, so §40's tooltip duty is met by
      // every one of them and the text cannot drift.
      tip: widget.hint ?? widget.label,
      debugName: widget.keyName,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        child: Focus(
          focusNode: _focusNode,
          canRequestFocus: enabled,
          onFocusChange: (hasFocus) {
            if (!mounted) return;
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
              child: _FocusRing(
                focused: _focused,
                radius: paint.radii.button,
                child: button,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// -- numeric input buffers ---------------------------------------------------

/// Keeps the buffer of an int field to
/// an incomplete-integer-shaped prefix ('', '-', digits) —
/// the amendment 17 rule that a lone '-' stays an
/// editing buffer instead of an instant rejection.
class _SignedIntegerBuffer extends TextInputFormatter {
  const _SignedIntegerBuffer();

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final text = newValue.text;
    final allowed = text.isEmpty || text == '-' || RegExp(r'^-?\d+$').hasMatch(text);
    return allowed ? newValue : oldValue;
  }
}

/// The [number] counterpart: an incomplete decimal/exponent prefix
/// is kept as the editing buffer.
class _NumberBuffer extends TextInputFormatter {
  const _NumberBuffer();

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final text = newValue.text;
    final allowed = RegExp(r'^-?(\d+(\.\d*)?|\.\d*)([eE][+-]?\d*)?$').hasMatch(text);
    return (text.isEmpty || text == '-') ? newValue : (allowed ? newValue : oldValue);
  }
}

// -- the inline structural mini-forms (slice 3c) -------------------------

/// The two inline mini-forms the structural affordances open.
enum _StructuralFormKind {
  /// key + value text → an `add` operation.
  add,

  /// new key text → a `rename` operation.
  rename,
}

/// The inline, dialog-less mini-form for one structural command:
/// a plain widgets-layer text field (or two) plus commit/
/// cancel, seeded empty. It mirrors the 3b scalar editor: the
/// commit calls [onSubmit] (which STAGES through the controller and
/// dry-runs), an empty submission commits NOTHING, and the
/// form does not close on a controller notification —
/// only commit or cancel close it (amendment 17's input
/// preservation). The value field takes STORED text, so a
/// `${VAR}` token is submitted verbatim.
class _InlineStructuralForm extends StatefulWidget {
  const _InlineStructuralForm({
    required this.kind,
    required this.path,
    required this.askKey,
    required this.onSubmit,
    required this.onCancel,
  });

  final _StructuralFormKind kind;
  final String path;
  final bool askKey;
  final Future<void> Function(String key, String value) onSubmit;
  final VoidCallback onCancel;

  @override
  State<_InlineStructuralForm> createState() => _InlineStructuralFormState();
}

class _InlineStructuralFormState extends State<_InlineStructuralForm> {
  late final TextEditingController _key;
  late final TextEditingController _value;

  // T-77: ONE node per field. The shared node made the two
  // `EditableText`s a single focus unit, so keyboard Tab could not
  // move between the new-key and the value field.
  late final FocusNode _keyFocus;
  late final FocusNode _valueFocus;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _key = TextEditingController();
    _value = TextEditingController();
    _keyFocus = FocusNode();
    _valueFocus = FocusNode();
  }

  @override
  void dispose() {
    _key.dispose();
    _value.dispose();
    _keyFocus.dispose();
    _valueFocus.dispose();
    super.dispose();
  }

  Future<void> _commit() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.onSubmit(_key.value.text.trim(), _value.value.text);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _label(AppLocalizations chrome) => switch (widget.kind) {
        _StructuralFormKind.add => chrome.formValueLabel,
        _StructuralFormKind.rename => chrome.formNewKeyLabel,
      };

  @override
  Widget build(BuildContext context) {
    final chrome = chromeOf(context);
    final paint = AisetPaint.of(context);
    final rename = widget.kind == _StructuralFormKind.rename;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.askKey) ...[
          Text(
            chrome.formKeyLabel,
            key: ValueKey<String>('form-key-label:${widget.path}'),
            style: paint.typography.label
                .merge(TextStyle(color: paint.secondaryText)),
          ),
          _field(paint, 'form-key',
              controllerText: _key,
              hint: chrome.hintFormKey,
              focusNode: _keyFocus),
        ],
        Text(
          _label(chrome),
          key: ValueKey<String>('form-value-label:${widget.path}'),
          style: paint.typography.label
              .merge(TextStyle(color: paint.secondaryText)),
        ),
        _field(
          paint,
          rename ? 'form-key' : 'form-value',
          controllerText: rename ? _key : _value,
          hint: rename ? chrome.hintFormKey : chrome.hintFormValue,
          focusNode: rename ? _keyFocus : _valueFocus,
        ),
        Padding(
          padding: EdgeInsets.only(top: paint.spacing.rowGap),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _FlatButton(
                label: chrome.actionCommit,
                keyName: 'form-commit:${widget.path}',
                onTap: _busy ? null : _commit,
              ),
              SizedBox(width: paint.spacing.controlGap),
              _FlatButton(
                label: chrome.actionCancel,
                keyName: 'form-cancel:${widget.path}',
                onTap: widget.onCancel,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _field(AisetPaint paint, String name,
      {required TextEditingController controllerText,
      required String hint,
      required FocusNode focusNode}) {
    // The accessible NAME of the field (amendment 40): the visible
    // `Text` label above it is a SIBLING node, so a screen reader
    // reaching the input would hear nothing useful. The descriptive
    // hint doubles as the semantics label, exactly the search-field
    // pattern (`editor_search.dart`): the outer Semantics label
    // merges onto the EditableText's own text-field node.
    return Semantics(
      label: hint,
      child: SizedBox(
        width: paint.spacing.fieldWidth,
        height: paint.spacing.fieldHeight,
        child: DecoratedBox(
          decoration:
              BoxDecoration(border: Border.all(color: paint.border)),
          child: Padding(
            padding: EdgeInsets.symmetric(
                horizontal: paint.spacing.fieldPadding,
                vertical: paint.spacing.fieldVertical),
            child: EditableText(
              key: ValueKey<String>('$name:${widget.path}'),
              controller: controllerText,
              focusNode: focusNode,
              style: paint.typography.field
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

// -- the shared row grid -------------------------------------------------------

/// The row-grid geometry ONE rendering of the tree shares: the
/// content-sized NAME column every row aligns its value to, and the
/// horizontal CONTENT INSET every row and heading sits behind.
///
/// Both exist for one reason each:
///
///  * `sharedNameColumnWidth` is report1/AISET-2's fix. The retired
///    mechanism was the fixed [_kAisetNameColumnMaxWidth]:
///    alignment across siblings was bought by reserving 260 px on
///    every row, so a ~60 px title opened ~180 px of dead
///    space. This scope carries the SAME shared column, but
///    measured from the names the visible rows actually paint
///    ([_AisetRowGrid.measure]) and capped by
///    [_kAisetNameColumnMaxWidth]. Alignment is preserved exactly (the
///    doc above the constant is still the goal: "align names and
///    values across siblings"); only the dead space goes away.
///  * `contentInset` is report2/AISET-11's fix: at a compact width the
///    tree owned no inset beyond the 8 px density token, so its text
///    started at 8 px and its separators spanned the physical viewport
///    next to a host that insets its own cards by 16. Inside the
///    compact breakpoint the inset is the form's own `spacing.gutter`
///    (16), outside it the row keeps its `density.rowHorizontal`
///    padding. A host therefore still drives the wide tree with
///    one token, and the compact inset is a documented breakpoint
///    value rather than a second geometry knob.
///
/// The scope is installed by `AisetEditor`'s own form
/// wrapper, INSIDE the width cap (so the inset rule reads the FORM
/// width, not an uncapped host surface), and it is deliberately OPTIONAL for
/// a row: [_NodeRow] without a grid above it falls back to the retired
/// fixed column and to the token inset, i.e. the pre-round shape rather than
/// a third one.
@immutable
class _AisetRowGrid extends InheritedWidget {
  const _AisetRowGrid({
    required this.sharedNameColumnWidth,
    required this.contentInset,
    required super.child,
  });

  /// The one NAME column width every row of this subtree aligns to,
  /// measured from the names those rows paint.
  final double sharedNameColumnWidth;

  /// The horizontal inset of the tree's content column, applied to
  /// the row block on BOTH sides and to the section headings, and
  /// therefore also the x every separator starts and ends at.
  final double contentInset;

  /// The grid this row subtree renders under, or `null` when it is mounted
  /// outside `AisetEditor`'s form wrapper.
  static _AisetRowGrid? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_AisetRowGrid>();

  /// The content inset of a form [formWidth] wide: the form's `gutter`
  /// while the form is a compact one (it cannot show two columns
  /// AND the tree is then read against the host's own inset cards), the
  /// row's own density padding everywhere else.
  ///
  /// 480 px is the breakpoint: the widest single part of the
  /// value group is the inline editor's `spacing.fieldWidth` (240) and the
  /// widest ordinary name cell is the [_kAisetNameColumnMaxWidth] cap, so
  /// BELOW 480 the two-column shape is already unreachable for a
  /// deep row (see the gate in [_NodeRow._titleAndValue]) and the
  /// tree is a stack, not a form. It is also the width class the
  /// report's own repro is in (390 px).
  static double insetFor({
    required double formWidth,
    required double rowHorizontal,
    required double gutter,
  }) {
    if (formWidth.isFinite && formWidth <= _kAisetCompactFormWidth) {
      return rowHorizontal > gutter ? rowHorizontal : gutter;
    }
    return rowHorizontal;
  }

  /// The shared name column of one rendering: the widest name the
  /// visible rows paint, capped by [_kAisetNameColumnMaxWidth]
  /// (report1/AISET-2's own suggestion: "size the shared
  /// name column to the widest visible title ... capped at a sensible maximum
  /// (e.g. 260)").
  ///
  /// There is deliberately NO lower clamp: a tree of one-word
  /// titles gets the column its titles need, which is the whole
  /// point of the change. What a narrow shared column
  /// costs is the two-column SHAPE, and that is decided per row by the
  /// cell/value gate in [_NodeRow._titleAndValue], which falls back to
  /// the content-aware flow rather than aligning to a fragment.
  ///
  /// [names] is one entry per VISIBLE row: its title at the `title`
  /// shape and, when the global technical-details disclosure shows it, its
  /// stored key at the `caption` shape — the key is the SECOND line of the
  /// name column, so it claims the column too, and it is measured with its
  /// OWN style because a key is not painted at the title's size.
  static double measureSharedNameColumn({
    required List<List<String?>> names,
    required TextDirection textDirection,
    required TextScaler textScaler,
    required TextStyle titleStyle,
    required TextStyle captionStyle,
  }) {
    var widest = 0.0;
    for (final name in names) {
      final title = _intrinsicWidth(name[0], titleStyle, textDirection, textScaler);
      // The key line is the smaller caption shape; it shares the
      // column, so the column is the wider of the two.
      final key = _intrinsicWidth(name[1], captionStyle, textDirection, textScaler);
      final row = title > key ? title : key;
      if (row > widest) widest = row;
    }
    return widest > _kAisetNameColumnMaxWidth ? _kAisetNameColumnMaxWidth : widest;
  }

  /// The single-line intrinsic width of [text] at [style], or 0 for nothing to
  /// reserve. `maxLines: 1` with no width constraint is what asks the
  /// paragraph for its natural width; a name longer than the cap is
  /// reported at its true width and the caller clamps it.
  static double _intrinsicWidth(
    String? text,
    TextStyle style,
    TextDirection direction,
    TextScaler scaler,
  ) {
    if (text == null || text.isEmpty) return 0;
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
  bool updateShouldNotify(_AisetRowGrid oldWidget) =>
      oldWidget.sharedNameColumnWidth != sharedNameColumnWidth ||
      oldWidget.contentInset != contentInset;
}

/// The form width at or below which the tree takes its compact content
/// inset (report2/AISET-11). See [_AisetRowGrid.insetFor].
const double _kAisetCompactFormWidth = 480;

/// The row-grid scope: measures the names the visible rows paint and
/// hands the shared column plus the content inset down to them.
///
/// A plain `StatelessWidget` + `LayoutBuilder` rather than a
/// `Table`/`SliverGrid` because the tree is a `Column` of rows a host may
/// wrap individually (`rowDecorator`) and the rows scroll inside the
/// pinned layout: a shared column needs one shared NUMBER, and
/// measuring the names is the cheapest way to get one without rebuilding
/// the tree as a table. The measurement is single-line text metrics over
/// the VISIBLE rows only, ONCE per build of the form — it is O(rows)
/// `TextPainter.layout()` calls of unconstrained single-line paragraphs,
/// which is what `Text` itself pays for every one of those lines
/// during the same frame.
///
/// It sits INSIDE the form's width cap so its `LayoutBuilder`
/// reads the FORM width (the width the pinned rows wrap at), never an
/// uncapped host surface.
class _RowGridScope extends StatelessWidget {
  const _RowGridScope({required this.names, required this.child});

  /// One entry per visible row: `[title, storedKey-or-null]`, the two lines
  /// the name column can paint.
  final List<List<String?>> names;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final paint = AisetPaint.of(context);
    return LayoutBuilder(
      builder: (context, constraints) => _AisetRowGrid(
        sharedNameColumnWidth: _AisetRowGrid.measureSharedNameColumn(
          names: names,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          titleStyle: paint.typography.title,
          captionStyle: paint.typography.caption,
        ),
        contentInset: _AisetRowGrid.insetFor(
          formWidth: constraints.maxWidth,
          rowHorizontal: paint.density.rowHorizontal,
          gutter: paint.spacing.gutter,
        ),
        child: child,
      ),
    );
  }
}
