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
// — its file doc lists every interim value each token extracted). Rows
// now read `AisetTheme.of(context)`, which falls back to the shipped
// default set when the tree carries no theme at all,
// so amendment 16's no-forced-theme bare render keeps its exact
// pixels. Primary text still sets NO color so it inherits the
// host's DefaultTextStyle (a bare tree falls back to the framework's
// own). Colors remain decorative: no meaning rides on a color alone
// (every state also carries TEXT — amendment 40's rule).

// -- the row ------------------------------------------------------------------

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
    required this.isOpen,
    required this.staged,
    required this.structuralStaged,
    required this.errors,
    required this.isEditing,
    required this.isAdding,
    required this.isRenaming,
    required this.isRevealed,
    required this.isHighlighted,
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
    final theme = AisetTheme.of(context);
    final defaultContent = Container(
      padding: EdgeInsets.symmetric(
          horizontal: theme.density.rowHorizontal,
          vertical: theme.density.rowVertical),
      // The reveal highlight is a DECORATION toggle only: a
      // key here would change `Widget.canUpdate` between frames
      // and remount the row subtree, destroying an open
      // inline editor (amendment 17).
      decoration: BoxDecoration(
        border: Border(
            bottom: BorderSide(
                color: theme.colors.border,
                width: theme.radii.borderWidth)),
        color: isHighlighted ? theme.colors.revealHighlight : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _firstLine(chrome, theme),
          if (_actionLine(chrome, theme) case final Widget actions) actions,
          if (_resolvedDescription(controller, binding) case final String help)
            Padding(
              padding: EdgeInsets.only(top: theme.spacing.micro),
              child: Text(
                help,
                key: ValueKey<String>('row-description:${binding.path}'),
                style: theme.typography.caption
                    .merge(TextStyle(color: theme.colors.secondaryText)),
              ),
            ),
          _indicatorLine(chrome, theme),
          for (final issue in errors) _errorChip(issue, theme),
        ],
      ),
    );
    final decorator = rowDecorator;
    return decorator == null
        ? defaultContent
        : decorator(context, binding.path, defaultContent);
  }

  /// The structural affordance line (slice 3c): add (a
  /// container row), remove, rename, and the move
  /// up/down pair — each rendered ONLY where the
  /// editor offers it (the controller's `canAdd`/`canRemove`/
  /// `canRename`/`canMove` RENDER hints AND, for a hidden-secret
  /// row, nothing at all — see `aiset_editor.dart`'s gating).
  /// The affordances STAGE operations; Apply commits
  /// the batch (`SPEC.md` amendment 8). A row with a
  /// form already open renders no line (one affordance
  /// in flight at a time).
  Widget? _actionLine(AppLocalizations chrome, AisetTheme theme) {
    if (isAdding || isRenaming || isEditing) return null;
    final buttons = <Widget>[
      // The add affordance of a CONTAINER row (an array
      // append or a dynamic-key object). The absent-key
      // row's create lives in the value column instead.
      if (canAddChild && binding.isContainer)
        _TapArea(
          keyName: 'row-action-add:${binding.path}',
          hint: chrome.hintAddChild,
          onTap: onAddStart,
          child: _ChipBox(
            label: chrome.actionAddDisabled,
            foreground: theme.colors.fieldText,
            keyName: 'row-action-add-label:${binding.path}',
          ),
        ),
      if (canRemoveRow)
        _TapArea(
          keyName: 'row-action-remove:${binding.path}',
          hint: chrome.hintRemove,
          onTap: onRemoveTap,
          child: _ChipBox(
            label: chrome.actionRemove,
            foreground: theme.colors.fieldText,
            keyName: 'row-action-remove-label:${binding.path}',
          ),
        ),
      if (canRenameRow)
        _TapArea(
          keyName: 'row-action-rename:${binding.path}',
          hint: chrome.hintRename,
          onTap: onRenameStart,
          child: _ChipBox(
            label: chrome.actionRename,
            foreground: theme.colors.fieldText,
            keyName: 'row-action-rename-label:${binding.path}',
          ),
        ),
      if (canMoveUp)
        _TapArea(
          keyName: 'row-action-up:${binding.path}',
          hint: chrome.hintMoveUp,
          onTap: () => onMove(-1),
          child: _ChipBox(
            label: chrome.actionMoveUp,
            foreground: theme.colors.fieldText,
            keyName: 'row-action-up-label:${binding.path}',
          ),
        ),
      if (canMoveDown)
        _TapArea(
          keyName: 'row-action-down:${binding.path}',
          hint: chrome.hintMoveDown,
          onTap: () => onMove(1),
          child: _ChipBox(
            label: chrome.actionMoveDown,
            foreground: theme.colors.fieldText,
            keyName: 'row-action-down-label:${binding.path}',
          ),
        ),
    ];
    if (buttons.isEmpty) return null;
    return Padding(
      padding: EdgeInsets.only(top: theme.spacing.formGap),
      child: Wrap(key: ValueKey<String>('row-actions:${binding.path}'),
          spacing: theme.spacing.chipGap,
          runSpacing: theme.spacing.formGap,
          children: buttons),
    );
  }

  Widget _firstLine(AppLocalizations chrome, AisetTheme theme) {
    return Padding(
      padding: EdgeInsets.only(left: theme.spacing.indent * binding.depth),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _toggleSlot(chrome, theme),
          Expanded(child: _titleAndValue(chrome, theme)),
        ],
      ),
    );
  }

  /// The expand/collapse affordance: a tappable glyph for a
  /// container, a spacer otherwise (amendment 15's expandable
  /// objects and arrays).
  Widget _toggleSlot(AppLocalizations chrome, AisetTheme theme) {
    if (!binding.isContainer) {
      return SizedBox(width: theme.spacing.toggleSlot);
    }
    final glyph =
        isOpen ? chrome.glyphExpanded : chrome.glyphCollapsed;
    return _TapArea(
      keyName: 'row-toggle:${binding.path}',
      hint: '${_resolvedTitle(controller, binding, chrome)} ($glyph)',
      onTap: onToggle,
      child: Padding(
        padding: EdgeInsets.only(
            right: theme.spacing.glyphGap, top: theme.spacing.micro),
        child: Text(glyph,
            style: theme.typography.control
                .merge(TextStyle(color: theme.colors.secondaryText))),
      ),
    );
  }

  Widget _titleAndValue(AppLocalizations chrome, AisetTheme theme) {
    final title = _resolvedTitle(controller, binding, chrome);
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: theme.spacing.chipGap,
      runSpacing: theme.spacing.formGap,
      children: [
        _ChipBox(
          label: _typeLabel(binding, chrome),
          foreground: theme.colors.secondaryText,
          keyName: 'row-type:${binding.path}',
        ),
        // No Flexible: Wrap gives each child the
        // row's max width, so a long title soft-wraps in place.
        Text(
          title,
          key: ValueKey<String>('row-title:${binding.path}'),
          style: theme.typography.title,
        ),
        if (binding.key.isNotEmpty && title != binding.key)
          Text(
            binding.key,
            key: ValueKey<String>('row-key:${binding.path}'),
            style: theme.typography.caption
                .merge(TextStyle(color: theme.colors.secondaryText)),
          ),
        _valueColumn(chrome, theme),
      ],
    );
  }

  /// The value column: the inline editor while editing, the
  /// six-state leaf text otherwise, and the ENABLED add command
  /// on an absent row of the absent-keys view (slice 3c — the
  /// amendment-15 add affordance mounted at 3b's placeholder).
  Widget _valueColumn(AppLocalizations chrome, AisetTheme theme) {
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
      return Text(
        _renderLeafValue(chrome, binding,
            valuesAsText: controller.valuesAsText),
        key: ValueKey<String>('row-value:${binding.path}'),
        style: TextStyle(color: theme.colors.secondaryText),
      );
    }
    if (binding.maskedSecret) {
      // Amendment 44 for a reader who MAY see the value: the fixed
      // mask by default, reveal is an explicit action.
      final text = isRevealed
          ? _renderLeafValue(chrome, binding,
              valuesAsText: controller.valuesAsText)
          : chrome.hiddenSecretMask;
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              text,
              key: ValueKey<String>('row-value:${binding.path}'),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          SizedBox(width: theme.spacing.chipGap),
          _TapArea(
            keyName: 'row-reveal:${binding.path}',
            hint: isRevealed ? chrome.actionHide : chrome.actionReveal,
            onTap: onRevealToggle,
            child: Text(
              isRevealed ? chrome.actionHide : chrome.actionReveal,
              style: theme.typography.caption
                  .merge(TextStyle(color: theme.colors.secondaryText)),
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
      final echo = Text(
        staged!.valueText ?? '',
        key: ValueKey<String>('row-staged:${binding.path}'),
        style: TextStyle(color: theme.colors.secondaryText),
        overflow: TextOverflow.ellipsis,
      );
      if (!_opensScalarEditor()) return echo;
      return _TapArea(
        keyName: 'row-edit:${binding.path}',
        hint: '${chrome.editorHint}: ${binding.path}',
        onTap: onEdit,
        child: echo,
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
      final value = Text(
          _renderLeafValue(chrome, binding,
              valuesAsText: controller.valuesAsText),
          key: ValueKey<String>('row-value:${binding.path}'));
      if (!canAddChild) {
        return Wrap(
          spacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            value,
            _ChipBox(
              label: chrome.actionAddDisabled,
              foreground: theme.colors.disabledText,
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
              foreground: theme.colors.fieldText,
              keyName: 'row-add-label:${binding.path}',
            ),
          ),
        ],
      );
    }
    final valueText = Text(
      _renderLeafValue(chrome, binding, valuesAsText: controller.valuesAsText),
      key: ValueKey<String>('row-value:${binding.path}'),
      style: _opensScalarEditor()
          ? null
          : TextStyle(color: theme.colors.secondaryText),
      overflow: TextOverflow.ellipsis,
    );
    if (!_opensScalarEditor()) {
      // A non-editable row taps into NOTHING (the indicator chips
      // state the reason: read-only / const / protected /
      // not-editable below).
      return valueText;
    }
    return _TapArea(
      keyName: 'row-edit:${binding.path}',
      hint: '${chrome.editorHint}: ${binding.path}',
      onTap: onEdit,
      child: valueText,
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

  /// The indicator chips: required, read-only, const,
  /// secret ('protected' — the amendment 44 label),
  /// invalid (the CURRENT snapshot's own error issues) and
  /// pending (the staged draft — slice 3c broadens the badge
  /// from `set`-only to ANY staged operation touching this
  /// row, via [structuralStaged]).
  Widget _indicatorLine(AppLocalizations chrome, AisetTheme theme) {
    final node = binding.node;
    final chips = <Widget>[
      if (structuralStaged)
        _ChipBox(
          label: chrome.badgePending,
          foreground: theme.colors.error,
          keyName: 'chip-pending:${binding.path}',
        ),
      if (node != null && node.required)
        _ChipBox(
          label: chrome.indicatorRequired,
          foreground: theme.colors.secondaryText,
          keyName: 'chip-required:${binding.path}',
        ),
      if (node != null && node.hasConst)
        _ChipBox(
          label: chrome.indicatorConst,
          foreground: theme.colors.secondaryText,
          keyName: 'chip-const:${binding.path}',
        ),
      if (node != null && node.readOnly && !node.hasConst)
        _ChipBox(
          label: chrome.indicatorReadOnly,
          foreground: theme.colors.secondaryText,
          keyName: 'chip-readonly:${binding.path}',
        ),
      if (node != null && node.secret)
        _ChipBox(
          label: chrome.indicatorSecret,
          foreground: theme.colors.secondaryText,
          keyName: 'chip-secret:${binding.path}',
        ),
      if (binding.invalidOnDisk)
        _ChipBox(
          label: chrome.indicatorInvalid,
          foreground: theme.colors.error,
          keyName: 'chip-invalid:${binding.path}',
        ),
      if (!_opensScalarEditor() &&
          !binding.isContainer &&
          !binding.secretHiddenHere &&
          node != null &&
          !node.readOnly &&
          !node.hasConst &&
          !node.secret &&
          binding.path.isNotEmpty)
        _ChipBox(
          label: chrome.reasonNotEditable,
          foreground: theme.colors.disabledText,
          keyName: 'chip-noteditable:${binding.path}',
        ),
    ];
    if (chips.isEmpty) {
      return SizedBox(
          width: theme.spacing.controlGap, height: theme.spacing.formGap);
    }
    return Padding(
      padding: EdgeInsets.only(top: theme.spacing.formGap),
      child: Wrap(
          spacing: theme.spacing.chipGap,
          runSpacing: theme.spacing.formGap,
          children: chips),
    );
  }

  /// The per-path validation chip (rule + the core's own
  /// message; an issue never contains a configured value).
  Widget _errorChip(AisetIssue issue, AisetTheme theme) {
    return Padding(
      padding: EdgeInsets.only(top: theme.spacing.formGap),
      child: Text(
        '${issue.rule}: ${issue.message}',
        key: ValueKey<String>('row-error:${binding.path}:${issue.rule}'),
        style: theme.typography.caption
            .merge(TextStyle(color: theme.colors.error)),
      ),
    );
  }
}

// -- title/text resolution ------------------------------------------------------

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

// -- small leaf widgets ---------------------------------------------------------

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
    final theme = AisetTheme.of(context);
    final chip = DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(
            color:
                disabled ? theme.colors.disabledText : theme.colors.border),
        borderRadius: BorderRadius.circular(theme.radii.chip),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
            horizontal: theme.spacing.chipPadding,
            vertical: theme.spacing.micro),
        child: Text(
          label,
          style:
              theme.typography.label.merge(TextStyle(color: foreground)),
        ),
      ),
    );
    return Semantics(
      key: ValueKey<String>(keyName),
      label: hint ?? label,
      button: true,
      enabled: !disabled,
      child: chip,
    );
  }
}

/// The widgets-layer tap target every interactive row piece
/// uses: a mouse cursor hint, a hit-test
/// that covers the whole child, and the
/// amendment 40 hint published to the semantics tree
/// (long-press on touch, hover on pointer — the
/// tooltip WIDGET needs an Overlay and arrives with
/// the 3e shell work; the semantics label is the accessible
/// hint in the embedded minimum).
// TODO(l10n-hints): stage-5 acceptance for amendments 40/44 —
// a hover/long-press `Tooltip` (Overlay-based, arriving with the
// 3e-ii shells) carrying the SAME localized hint text this control
// already publishes to semantics, on EVERY interactive control this
// file owns (_TapArea/_ChipBox/_FlatButton rows, inline
// editors and mini-forms). Deliberately NOT half-built in the
// l10n-machinery slice.
class _TapArea extends StatelessWidget {
  const _TapArea({
    required this.keyName,
    required this.hint,
    required this.onTap,
    required this.child,
  });

  final String keyName;
  final String hint;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Semantics(button: true, label: hint, child: KeyedSubtree(
            key: ValueKey<String>(keyName),
            child: child,
          )),
        ),
      );
}

// -- the inline scalar editor ------------------------------------------------------

/// The inline editor for one typed scalar leaf: a text buffer
/// seeded with the STORED text, commit/cancel buttons, the explicit
/// choice buttons for an enum/bool node, and a
/// buffer formatter for numeric nodes.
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
    final theme = AisetTheme.of(context);
    final node = widget.binding.node;
    final type = node?.type ?? 'any';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '${chrome.editorHint} (${_typeLabel(widget.binding, chrome)})',
          key: ValueKey<String>('editor-hint:${widget.binding.path}'),
          style: theme.typography.label
              .merge(TextStyle(color: theme.colors.secondaryText))),
        SizedBox(
          width: theme.spacing.fieldWidth,
          height: theme.spacing.fieldHeight,
          child: DecoratedBox(
            decoration: BoxDecoration(
                border: Border.all(color: theme.colors.border)),
            child: Padding(
              padding: EdgeInsets.symmetric(
                  horizontal: theme.spacing.fieldPadding,
                  vertical: theme.spacing.fieldVertical),
              child: EditableText(
                key: ValueKey<String>('editor-field:${widget.binding.path}'),
                controller: _text,
                focusNode: _focus,
                style: theme.typography.field
                    .merge(TextStyle(color: theme.colors.fieldText)),
                cursorColor: theme.colors.fieldText,
                backgroundCursorColor: theme.colors.border,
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
        if (_choiceValues(node, chrome) case final List<String> choices)
          Padding(
            padding: EdgeInsets.only(top: theme.spacing.rowGap),
            child: Wrap(
              spacing: 6,
              runSpacing: 2,
              children: [
                for (final choice in choices)
                  _TapArea(
                    keyName: 'editor-choice:${widget.binding.path}:$choice',
                    hint: choice,
                    onTap: () => _setBuffer(choice),
                    child: _ChipBox(
                      label: choice,
                      foreground: theme.colors.fieldText,
                      keyName: 'editor-choice-label:${widget.binding.path}:$choice',
                    ),
                  ),
              ],
            ),
          ),
        Padding(
          padding: EdgeInsets.only(top: theme.spacing.rowGap),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _FlatButton(
                label: chrome.actionCommit,
                keyName: 'editor-commit:${widget.binding.path}',
                onTap: _busy ? null : _commit,
              ),
              SizedBox(width: theme.spacing.controlGap),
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

/// A plain widgets-layer button (no Material leaf
/// control is required to render the editor — amendment 17;
/// disabled = greyed + no callback). [hint] is the
/// amendment-40 control hint published to the semantics tree.
class _FlatButton extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final theme = AisetTheme.of(context);
    final enabled = onTap != null;
    final button = DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(
            color: enabled ? theme.colors.border : theme.colors.disabledText),
        borderRadius: BorderRadius.circular(theme.radii.button),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
            horizontal: theme.spacing.buttonGap,
            vertical: theme.spacing.fieldVertical),
        child: Text(
          label,
          style: theme.typography.control.merge(TextStyle(
              color: enabled
                  ? theme.colors.fieldText
                  : theme.colors.disabledText)),
        ),
      ),
    );
    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Semantics(
          key: ValueKey<String>(keyName),
          button: true,
          enabled: enabled,
          label: hint ?? label,
          child: button,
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
  late final FocusNode _focus;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _key = TextEditingController();
    _value = TextEditingController();
    _focus = FocusNode();
  }

  @override
  void dispose() {
    _key.dispose();
    _value.dispose();
    _focus.dispose();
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
    final theme = AisetTheme.of(context);
    final rename = widget.kind == _StructuralFormKind.rename;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.askKey) ...[
          Text(
            chrome.formKeyLabel,
            key: ValueKey<String>('form-key-label:${widget.path}'),
            style: theme.typography.label
                .merge(TextStyle(color: theme.colors.secondaryText)),
          ),
          _field(theme, 'form-key',
              controllerText: _key, hint: chrome.hintFormKey),
        ],
        Text(
          _label(chrome),
          key: ValueKey<String>('form-value-label:${widget.path}'),
          style: theme.typography.label
              .merge(TextStyle(color: theme.colors.secondaryText)),
        ),
        _field(
          theme,
          rename ? 'form-key' : 'form-value',
          controllerText: rename ? _key : _value,
          hint: rename ? chrome.hintFormKey : chrome.hintFormValue,
        ),
        Padding(
          padding: EdgeInsets.only(top: theme.spacing.rowGap),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _FlatButton(
                label: chrome.actionCommit,
                keyName: 'form-commit:${widget.path}',
                onTap: _busy ? null : _commit,
              ),
              SizedBox(width: theme.spacing.controlGap),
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

  Widget _field(AisetTheme theme, String name,
      {required TextEditingController controllerText, required String hint}) {
    return SizedBox(
      width: theme.spacing.fieldWidth,
      height: theme.spacing.fieldHeight,
      child: DecoratedBox(
        decoration:
            BoxDecoration(border: Border.all(color: theme.colors.border)),
        child: Padding(
          padding: EdgeInsets.symmetric(
              horizontal: theme.spacing.fieldPadding,
              vertical: theme.spacing.fieldVertical),
          child: EditableText(
            key: ValueKey<String>('$name:${widget.path}'),
            controller: controllerText,
            focusNode: _focus,
            style: theme.typography.field
                .merge(TextStyle(color: theme.colors.fieldText)),
            cursorColor: theme.colors.fieldText,
            backgroundCursorColor: theme.colors.border,
          ),
        ),
      ),
    );
  }
}
