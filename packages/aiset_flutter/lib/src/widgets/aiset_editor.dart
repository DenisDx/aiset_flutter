/// The default tree rendering of the Flutter editor layer
/// (`SPEC.md` amendments 15, 16 and 17, stage-3 slice 3b):
/// the minimal-embedded `AisetEditor` widget over the headless
/// [AisetEditorController].
///
/// HUI-09: every widget here READS bindings derived from the
/// controller's public state (the authorized snapshot, the descriptor,
/// the staged draft, the remembered validation) and every command goes
/// BACK through the controller — no widget touches storage, the
/// [AisetService] or the authorization code directly, and no
/// visible button replaces a service check.
///
/// Amendment 16 (minimal embedded integration): this widget creates
/// NO MaterialApp, router or global theme, and the production tree
/// requires none — it renders under a bare `pumpWidget` with no
/// ancestors at all. Where an ancestor already provides direction and
/// media metrics the editor inherits them; where none does it supplies
/// the plain inherited widgets itself (see
/// [ensureHostBasics]) — never an app shell. The editor uses NO Material
/// leaf controls: rows, buttons and the inline editor are
/// widgets-layer primitives, so amendment 17's rule "the public
/// presentation contract MUST NOT require specific Material controls"
/// holds for the default UI itself.
///
/// DECISION(l10n-ancestor): every chrome string is an ARB resource
/// compiled by `flutter gen-l10n` into `AppLocalizations`
/// (`lib/l10n/app_en.arb`, `SPEC_.md` amendment 40) and read
/// through [chromeOf], which needs a [Localizations] ancestor.
/// A host that embeds the editor under its own app shell ALREADY has
/// one; when it also carries an `AppLocalizations.delegate` the
/// editor uses the host's instance verbatim, so the host's own
/// MaterialApp locale flows into the chrome exactly like it
/// flows into the descriptor titles. When a host scope exists but
/// carries no chrome delegate, the editor adds ONLY that delegate
/// through [Localizations.override] for its own
/// subtree, keeping the host locale. When the tree is BARE —
/// the amendment-16 minimum with no ancestors at all — the editor
/// injects a [Localizations] scoped to itself with the resolved
/// chrome locale. The locale resolution order is
/// `SPEC.md` amendment 20's: a host-provided [Localizations] locale
/// first, then the platform locales matched against
/// [AppLocalizations.supportedLocales], then the `en` template.
/// Every delegate the editor injects loads synchronously, so strings
/// are present on the FIRST pumped frame; the injected [Localizations]
/// necessarily provides a [WidgetsLocalizations] (framework
/// assertion, hence [DefaultWidgetsLocalizations.delegate]), and
/// the shared `ensureHostBasics` helper re-states the AMBIENT
/// [Directionality] inside that scope so the injection changes no
/// direction behavior.
/// The injected chrome delegate CLAIMS every locale and clamps an
/// unshipped one to a shipped resource
/// (its locale-claiming, clamping chrome delegate) — the plain
/// generated delegate would load nothing for an unshipped host
/// locale. The framework's
/// [Localizations] also calls `setApplicationLocale` for its locale
/// — the same thing every WidgetsApp does with its own app
/// locale, and in the bare case the editor is the only
/// localizable component on screen. Stage 5 adds the
/// other languages and the amendment-40 REPORTED locale fallback
/// (until then a not-yet-shipped locale renders the English
/// template — the clamp — and this is the documented, visible gap,
/// not a silent one).
library;

import 'dart:async' show Timer;
import 'dart:convert' show jsonDecode, jsonEncode;

import 'package:aiset_core/aiset_core.dart';
import 'package:flutter/services.dart' show TextInputFormatter;
import 'package:flutter/widgets.dart';

import '../../l10n/app_localizations.dart';
import '../controller/controller.dart';
import '../theme/aiset_theme.dart';
import 'aiset_host_basics.dart';
import 'theme_resolve.dart';

part 'bindings.dart';
part 'editor_rows.dart';
part 'editor_toolbar.dart';
part 'editor_status.dart';
part 'editor_search.dart';

/// The default editor: the mandatory-usable tree of the document
/// with the minimal editable scalar path.
///
/// The minimal embedding shape of `SPEC.md` amendment 16:
///
/// ```dart
/// AisetEditor(controller: controller)
/// ```
///
/// The editor does NOT dispose [controller] — the host owns it
/// (amendment 18). While [AisetEditorController.snapshot] is null the
/// editor asks the controller to [AisetEditorController.load] once and
/// renders a placeholder meanwhile; a load failure leaves the
/// placeholder (the refusal itself reaches the host exactly like
/// any other command refusal; slice 3d's panels render the
/// document/validation state once a snapshot exists).
///
/// What the tree renders (slice 3b):
///
///  * every section/node of the AUTHORIZED view with its descriptor
///    title/description resolved for the controller's
///    locale ([AisetEditorController.locale]), and distinct row
///    treatments for the six leaf states of `SPEC.md` amendment 2
///    (absent / explicit null / false / 0 / "" / default-applied —
///    see `bindings.dart`);
///  * the indicator set of amendment 15 derivable from public state:
///    required, read-only, const, secret (`SPEC_.md` amendment 44:
///    a secret the principal may not read renders value HIDDEN +
///    label + reason, NEVER value text; a readable one renders a
///    fixed mask with an explicit reveal action), default-applied,
///    and the invalid-on-disk marker the snapshot's own error issues
///    carry;
///  * expand/collapse of every container honoring the controller's
///    expandAll/collapseAll view hints, with per-row taps;
///  * the inline scalar editor for a typed leaf: commit stages an
///    [AisetOperationKind.set] through the controller and opens the
///    service's [AisetEditorController.validatePending]; staged rows
///    carry a pending badge and per-path error chips come from
///    [AisetEditorController.lastValidation];
///  * the absent-keys view behind the controller's showAbsent flag:
///    declared-but-absent children render as rows with a DISABLED
///    'add'-style placeholder affordance (the real add/remove/rename/
///    move command UI is slice 3c).
///
/// What slice 3d adds:
///
///  * the search bar and its live results panel
///    (`editor_search.dart`): the rows are the controller's
///    `search` output rendered verbatim — no second filtering, no
///    bypass (`SPEC_.md` amendment 42, SEC-01) — and only
///    amendment 44's mask is a presentation decision made here;
///  * the reveal flow: tapping a result or an issue's Reveal calls
///    [AisetEditorController.revealPath] and expands the target's
///    ancestors in the WIDGET's expansion state (the controller
///    owns no per-row expansion — see
///    [_AisetEditorState._reveal]), briefly highlights the target
///    row, and answers a withheld/redacted/absent/undeclared path
///    with its honest reason string;
///  * the diagnostics panel (`editor_status.dart`): the snapshot's
///    issues, the current validation's issues, and the issues of
///    a refused Apply, each with its path and a Reveal button;
///  * the extended status line: the dirty chip, the conflict chip
///    (which links to the banner — the banner keeps its single
///    owner in `editor_toolbar.dart`), the stale-validation
///    notice, the non-`file` loaded-from note, and one owner for
///    the invalid-on-disk display.
///
/// Extension points stay deliberately minimal per `SPEC.md`
/// amendment 17 (the full override system is NOT this slice): the
/// [rowDecorator] slot wraps each row's default content without
/// copying the row implementation, and the row builders dispatch on
/// the node's semantic type — the 3e renderer/override registry plugs
/// into the same seam without the widgets changing.
class AisetEditor extends StatefulWidget {
  /// The editor over [controller].
  const AisetEditor({
    super.key,
    required this.controller,
    this.rowDecorator,
  });

  /// The headless controller this presentation reads and commands
  /// through.
  final AisetEditorController controller;

  /// DECISION(minimal-slots): the only slot this slice opens — it
  /// wraps a node row's default content (a decorator in amendment
  /// 17's sense) without copying the row implementation. Null renders
  /// the default content unchanged.
  final Widget Function(BuildContext context, String path, Widget defaultContent)? rowDecorator;

  @override
  State<AisetEditor> createState() => _AisetEditorState();
}

class _AisetEditorState extends State<AisetEditor> {
  /// The pointer whose inline scalar editor is open, or `null`.
  String? _editingPath;

  /// The container pointer whose inline ADD mini-form is open
  /// (slice 3c), or `null`.
  String? _addingPath;

  /// The object-member pointer whose inline RENAME mini-form is
  /// open (slice 3c), or `null`.
  String? _renamingPath;

  /// Whether the pending-draft panel is expanded (slice 3c).
  bool _draftExpanded = true;

  /// Whether the search-results panel is expanded (slice 3d).
  bool _searchExpanded = true;

  /// Whether the diagnostics panel is expanded (slice 3d).
  bool _diagnosticsExpanded = true;

  /// The query buffer of the search field (slice 3d). Owned by the
  /// STATE — not the panel widget — so a controller
  /// notification (stage/validate) rebuilds the tree without
  /// clearing what the user typed (`SPEC.md` amendment 17's
  /// input preservation), and the live results re-run
  /// against it on every keystroke.
  final TextEditingController _search = TextEditingController();

  /// The last reveal feedback line (slice 3d), or `null` for no
  /// message. A non-found reveal sets it; a found reveal, a new
  /// query and the clear button drop it.
  String? _revealMessage;

  /// The pointer whose row a reveal last
  /// highlighted, while the highlight is pending its timer.
  String? _highlightPath;
  Timer? _highlightTimer;

  /// The issues of the LAST refused/failed Apply
  /// (slice 3d): applyPending clears the remembered validation,
  /// so without keeping this result the diagnostics panel
  /// would go empty exactly when the reason matters. A
  /// successful apply, a new stage/clear and a
  /// reload drop it.
  AisetApplyOutcome? _lastApply;

  /// The identity of the conflict whose banner the user
  /// dismissed with keep-staged. The controller keeps
  /// `conflict != null` (the draft survives); this is
  /// presentation only, and a NEW conflict (a different
  /// revision pair) re-surfaces the banner.
  String? _dismissedConflictKey;

  /// The toolbar status line, or `null` for
  /// no message. Set by a Validate/Apply/Reload command.
  String? _statusMessage;
  bool _statusIsError = false;

  /// Whether a toolbar command is in flight (blocks
  /// re-entrancy; the service serializes commits regardless).
  bool _busy = false;

  /// The readable-secret rows whose value is explicitly revealed
  /// (`SPEC_.md` amendment 44: reveal is an explicit action, never the
  /// default). Only pointers whose value the principal may already
  /// read enter this set — a hidden secret has no reveal affordance to
  /// set it with, so no reveal here ever discloses a value the
  /// service withheld.
  final Set<String> _revealed = <String>{};

  /// Per-row expansion state layered on the controller's view hints
  /// (see [_openContainerSet]).
  final Set<String> _collapsed = <String>{};
  final Set<String> _openExplicitly = <String>{};

  /// The hint values the expansion sets were last synced to, so an
  /// expandAll/collapseAll command resets the other layer once.
  bool _lastAllExpanded = false;
  bool _lastAllCollapsed = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerChanged);
    if (widget.controller.snapshot == null) {
      _loadInitial();
    }
  }

  @override
  void didUpdateWidget(AisetEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      widget.controller.addListener(_onControllerChanged);
      _editingPath = null;
      _addingPath = null;
      _renamingPath = null;
      _revealed.clear();
      _revealMessage = null;
      _lastApply = null;
      _setSearchQuery('');
      if (widget.controller.snapshot == null) {
        _loadInitial();
      }
    }
  }

  @override
  void dispose() {
    _highlightTimer?.cancel();
    _search.dispose();
    widget.controller.removeListener(_onControllerChanged);
    super.dispose();
  }

  /// Rebuilds on every controller notification. The notification
  /// carries no payload and NOTHING here resets the inline editor: a
  /// stage/validate notification must not destroy the input buffer
  /// (`SPEC.md` amendment 17). The editor closes by commit, cancel, or
  /// a controller swap; a committed document change swaps the row's
  /// binding, and the staged echo replaces the value column.
  ///
  /// Slice 3d: a DRAFT-EPOCH change drops the remembered refused
  /// apply (its issues described the batch as it
  /// was), and a snapshot-revision change drops a stale reveal
  /// message and highlight.
  void _onControllerChanged() {
    if (!mounted) return;
    final controller = widget.controller;
    if (controller.draftEpoch != _draftEpochSeen) {
      _draftEpochSeen = controller.draftEpoch;
      _lastApply = null;
    }
    final revision = controller.snapshot?.sourceRevision;
    if (revision != _snapshotRevisionSeen) {
      _snapshotRevisionSeen = revision;
      _revealMessage = null;
      _highlightPath = null;
    }
    setState(() {});
  }

  int _draftEpochSeen = 0;
  String? _snapshotRevisionSeen;

  Future<void> _loadInitial() async {
    try {
      await widget.controller.load();
    } on AisetFailure {
      // The editor keeps its placeholder; surfacing the refusal as a
      // panel is the 3d error display. A host that wants the failure
      // itself awaits controller.load() before mounting.
      return;
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    _syncExpansionHints(controller);
    final snapshot = controller.snapshot;
    if (snapshot == null) {
      return ensureHostBasics(
        // The paint (and the chrome) must resolve INSIDE the
        // injected host basics: the editor's own `context` sits
        // ABOVE the fallback Theme [ensureHostBasics] may
        // inject, and a bare tree must paint the shipped
        // tokens, not Material's internal fallback.
        Builder(
          builder: (context) =>
              _withShellTextDefaults(context, const _StatusPlaceholder()),
        ),
      );
    }
    final model = _buildTreeModel(
      snapshot: snapshot,
      descriptor: controller.descriptor,
      showAbsent: controller.showAbsent,
    );
    final openContainers = _openContainerSet(model);
    final order = _visibleOrder(model, openContainers);
    final staged = _stagedSets(controller.pendingOperations);
    final structural = _stagedTargets(controller.pendingOperations);
    final errorsByPath = _currentErrorPaths(controller);
    final conflict = controller.conflict;
    final showConflictBanner =
        conflict != null && _conflictKey(conflict) != _dismissedConflictKey;
    final currentValidation = controller.lastValidation;
    final validationForPanel = currentValidation != null &&
            controller.validationIsCurrent(currentValidation)
        ? currentValidation
        : null;
    final diagnostics =
        _diagnosticsOf(chromeOf(context), snapshot, validationForPanel, _lastApply);
    final ownership = _invalidOwnership(snapshot);
    final bannerShowsInvalid = ownership == _InvalidOwnership.banner;

    final rows = <Widget>[
      _DraftToolbar(
        controller: controller,
        onApply: _apply,
        onValidate: _validate,
        onReload: _reload,
      ),
      _StatusLine(text: _statusMessage, isError: _statusIsError),
      _StatusChips(
        controller: controller,
        ownership: ownership,
        onConflictTap: _surfaceConflictBanner,
      ),
      _SearchPanel(
        controller: controller,
        text: _search,
        onQueryChanged: _setSearchQuery,
        resultsExpanded: _searchExpanded,
        onToggleResults: () => setState(() => _searchExpanded = !_searchExpanded),
        onReveal: _reveal,
        onSecretValueToggle: (path) => setState(() {
          if (!_revealed.remove(path)) _revealed.add(path);
        }),
        revealedValues: _revealed,
        revealMessage: _revealMessage,
      ),
      if (showConflictBanner)
        _ConflictBanner(
          conflict: conflict,
          onAdopt: _adoptConflict,
          onKeepStaged: () => setState(() => _dismissedConflictKey = _conflictKey(conflict)),
        ),
      if (controller.isDirty)
        _DraftPanel(
          controller: controller,
          model: model,
          expanded: _draftExpanded,
          onToggle: () => setState(() => _draftExpanded = !_draftExpanded),
        ),
      if (diagnostics.isNotEmpty)
        _DiagnosticsPanel(
          controller: controller,
          entries: diagnostics,
          expanded: _diagnosticsExpanded,
          onToggle: () => setState(() => _diagnosticsExpanded = !_diagnosticsExpanded),
          onReveal: _reveal,
        ),
      if (bannerShowsInvalid) _DocumentBanner(reason: snapshot.invalidReason),
      for (final path in order)
        _NodeRow(
          key: ValueKey<String>('node-row:$path'),
          controller: controller,
          rowDecorator: widget.rowDecorator,
          binding: model[path]!,
          isOpen: openContainers.contains(path),
          staged: staged[path],
          structuralStaged: structural.contains(path),
          errors: errorsByPath[path] ?? const [],
          isEditing: _editingPath == path,
          isAdding: _addingPath == path,
          isRenaming: _renamingPath == path,
          isRevealed: _revealed.contains(path),
          isHighlighted: _highlightPath == path,
          canAddChild: _offersAdd(path, model),
          canRemoveRow: _offersRemove(path, model),
          canRenameRow: _offersRename(path, model),
          canMoveUp: _moveBounds(path, model).up,
          canMoveDown: _moveBounds(path, model).down,
          onToggle: () => setState(() => _toggleExpansion(controller, model, path)),
          onEdit: () => setState(() {
            _editingPath = path;
            _addingPath = null;
            _renamingPath = null;
          }),
          onEdited: () => setState(() => _editingPath = null),
          onAddStart: () => setState(() {
            _addingPath = path;
            _editingPath = null;
            _renamingPath = null;
          }),
          onAddSubmit: (key, value) => _submitAdd(path, model, key, value),
          onAddCancel: () => setState(() => _addingPath = null),
          onRemoveTap: () => _submitRemove(path),
          onRenameStart: () => setState(() {
            _renamingPath = path;
            _editingPath = null;
            _addingPath = null;
          }),
          onRenameSubmit: (newKey) => _submitRename(path, newKey),
          onRenameCancel: () => setState(() => _renamingPath = null),
          onMove: (delta) => _stageMove(path, delta),
          onRevealToggle: () => setState(() {
            if (!_revealed.remove(path)) _revealed.add(path);
          }),
        ),
    ];

    return ensureHostBasics(
      // R5 (T-91c2): the paint AND the ambient default must
      // resolve INSIDE the host basics the editor injects — the
      // State's own `context` sits ABOVE a fallback [Theme]
      // `ensureHostBasics` may add, and a bare tree must
      // resolve the shipped scheme, not Material's internal
      // fallback theme. Under a host the `Builder`
      // resolves through the host's `Theme` exactly as before
      // (the injection is conditional), so nothing changes.
      Builder(
        builder: (context) => _withShellTextDefaults(
          context,
          SingleChildScrollView(
            key: const ValueKey<String>('aiset-editor-scroll'),
            child: Column(
              key: const ValueKey<String>('aiset-editor-tree'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: rows,
            ),
          ),
        ),
      ),
    );
  }

  /// The shell's OWN ambient `DefaultTextStyle` (T-90 / S4f,
  /// `SPEC_.md` amendment 48.1: text that names no style of its own
  /// MUST still resolve to readable standard text).
  ///
  /// `Text` merges its style INTO the nearest `DefaultTextStyle`,
  /// and `AisetSettingsApp`'s `MaterialApp` installs Flutter's PRIVATE
  /// `_errorTextStyle` as the app-wide one (`WidgetsApp.textStyle`,
  /// `flutter/lib/src/material/app.dart`): error red, monospace,
  /// 48 px, yellow double underline. Because `TextStyle.merge`
  /// takes every non-null property of the incoming style, even
  /// a line that named only a color and a weight still picked up
  /// the monospace family and the underline.
  ///
  /// So this installs a real default for the editor subtree:
  /// `fieldText` on the `field` shape plus an explicit no-decoration.
  /// It is deliberately local to the editor's own subtree and NOT a
  /// `DefaultTextStyle.merge` — merging would carry the error style's
  /// family, size and underline forward. A host that wraps the
  /// editor still controls everything outside it (amendment 16's
  /// "MUST NOT overwrite the host globally").
  static Widget _withShellTextDefaults(BuildContext context, Widget child) {
    final paint = AisetPaint.of(context);
    return DefaultTextStyle(
      style: paint.typography.field.merge(TextStyle(
            color: paint.primaryText,
            decoration: TextDecoration.none,
          )),
      child: child,
    );
  }

  // -- search and reveal (slice 3d) ------------------------------------

  /// Applies a new search query: the buffer, the live
  /// re-run the panel performs on the next build, and
  /// dropping the stale reveal feedback. The
  /// buffer assignment is value-equal-stable, so
  /// re-running the same query never rebuilds the field.
  void _setSearchQuery(String query) {
    if (_search.value.text != query) {
      _search.value = TextEditingValue(
        text: query,
        selection: TextSelection.collapsed(offset: query.length),
      );
    }
    setState(() => _revealMessage = null);
  }

  /// Reveal (`SPEC.md` amendment 15, `SPEC_.md` amendment 44's
  /// honest gate): resolve through the CONTROLLER —
  /// revealPath is the authorized answer and never a storage
  /// poke — then make the target visible in the tree and
  /// highlight it briefly.
  ///
  /// The expansion mechanics (documented, since the controller
  /// owns NO per-row expansion): the tree's open set comes
  /// from `_openContainerSet` — every container EXCEPT the
  /// widget-state `_collapsed` set (the default / after
  /// `expandAll`), or ONLY the widget-state `_openExplicitly`
  /// chain after `collapseAll`. Reveal therefore touches the
  /// widget sets only:
  ///
  ///  * after `collapseAll`: add every ANCESTOR of the target
  ///    that is a row of the current model (the same shape a
  ///    tap-into-a-collapsed-subtree already produces);
  ///  * otherwise: remove every ancestor AND the target itself
  ///    from `_collapsed` — removing the target from the set
  ///    is what reopens a leaf subtree the user had folded,
  ///    and an ancestor no longer in the set re-descends its
  ///    chain because visibility is per-ancestor.
  ///
  /// A target the PROJECTION hides (a secret subtree of
  /// a no-readSecret principal) has no expanded path to
  /// it — the snapshot's `secret_redacted` report owns
  /// that row, exactly like the tree does elsewhere — and the
  /// honest reason string answers instead of a reveal.
  void _reveal(String path) {
    final controller = widget.controller;
    final target = controller.revealPath(path);
    final model = target.found
        ? _buildTreeModel(
            snapshot: controller.snapshot!,
            descriptor: controller.descriptor,
            showAbsent: controller.showAbsent,
          )
        : null;
    final inTree = model != null && model.rowsByKey.containsKey(path);
    setState(() {
      if (!target.found) {
        _revealMessage = _revealFeedback(chromeOf(context), target);
        return;
      }
      if (!inTree) {
        // Found in the authorized view but NOT a row the
        // widget renders — the only way is an ancestor
        // the governance pruning keeps out of the model
        // (the same rule the tree itself applies).
        // Saying "not visible" is honest; claiming a reveal
        // of an invisible row would not be.
        final chrome = chromeOf(context);
        _revealMessage = '${chrome.revealNotVisible} '
            '(${path.isEmpty ? chrome.labelRoot : path})';
        return;
      }
      _revealMessage = null;
      _expandForReveal(path, model);
      _highlightPath = path;
      _highlightTimer?.cancel();
      _highlightTimer =
          Timer(AisetTheme.of(context).motion.revealHighlight, () {
        if (!mounted) return;
        setState(() => _highlightPath = null);
      });
    });
  }

  /// The expansion half of [_reveal]; see its
  /// doc for why this is widget state.
  void _expandForReveal(String path, _TreeModel model) {
    final controller = widget.controller;
    final ancestors = _ancestorRows(path, model);
    if (controller.allCollapsed) {
      _openExplicitly.addAll(ancestors);
      return;
    }
    _collapsed
      ..removeAll(ancestors)
      ..remove(path);
  }

  /// The model rows strictly above [path], innermost first; an
  /// ancestor the model does not hold (undeclared, pruned)
  /// addresses no row and is skipped.
  static List<String> _ancestorRows(String path, _TreeModel model) {
    final out = <String>[];
    try {
      for (final prefix in pointerPrefixes(path)) {
        if (prefix == path) continue;
        if (model.rowsByKey.containsKey(prefix)) out.add(prefix);
      }
    } on Object {
      return const [];
    }
    return out;
  }

  /// The conflict chip's action: re-surface the banner of
  /// the CURRENT conflict identity (the notice may be
  /// dismissed while the document state stands — amendment
  /// 8's "keeps the draft and offers reread" needs a reachable
  /// reminder). When the banner already shows this is
  /// a no-op.
  void _surfaceConflictBanner() {
    final conflict = widget.controller.conflict;
    if (conflict == null) return;
    if (_dismissedConflictKey == null) return;
    setState(() => _dismissedConflictKey = null);
  }

  // -- commands (all through the controller; HUI-09) ----------------------

  /// Stages and dry-runs, mirroring the 3b scalar loop: every
  /// affordance STAGES, the service re-checks the whole candidate,
  /// and NOTHING is applied per click — create-then-fill
  /// atomicity stays batch-level (amendment 8): the draft
  /// commits through one Apply.
  Future<void> _stageAndValidate(List<AisetOperation> operations) async {
    final staged = [for (final op in operations) if (!_incomplete(op)) op];
    if (staged.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _addingPath = null;
      _renamingPath = null;
    });
    try {
      await widget.controller.stageOperations(staged);
      try {
        // The check is the SERVICE's (HUI-09); its answer renders
        // as chips from the controller state.
        await widget.controller.validatePending();
      } on AisetFailure {
        // A refusal is the controller's state for the banner/panel;
        // the draft stands.
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Whether a staged submission is incomplete local input
  /// (amendment 17: an empty value buffer commits NOTHING;
  /// `set`/`add` carry their value in [AisetOperation.valueText],
  /// the pointer kinds carry paths and keys instead).
  bool _incomplete(AisetOperation op) =>
      (op.kind == AisetOperationKind.set || op.kind == AisetOperationKind.add) &&
      ((op.valueText ?? '').trim().isEmpty);

  Future<void> _validate() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final check = await widget.controller.validatePending();
      final chrome = chromeOf(context);
      _setStatus(
        check.failure != null
            ? '${chrome.statusRefused} (${check.failure!.code})'
            : check.valid
                ? '${chrome.actionValidate}: ok'
                : '${chrome.actionValidate}: '
                    '${check.issues.length} issue(s)',
        isError: check.failure != null || !check.valid,
      );
    } on AisetFailure catch (failure) {
      final chrome = chromeOf(context);
      _setStatus('${chrome.statusRefused} (${failure.code})',
          isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _apply() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final outcome = await widget.controller.applyPending();
      // Remember the refused/failed outcome: the controller
      // cleared `lastValidation` on the refusal, so this capture is
      // what keeps the apply-origin issues in the diagnostics
      // panel (see [_lastApply]). A success drops it; a later draft
      // change drops it through the epoch wiring in
      // [_onControllerChanged].
      if (mounted) {
        setState(() {
          _lastApply =
              outcome.status == AisetApplyStatus.applied ? null : outcome;
        });
      }
      _setStatus(_applyStatusText(chromeOf(context), outcome),
          isError: outcome.status != AisetApplyStatus.applied);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reload() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final result = await widget.controller.reload();
      final chrome = chromeOf(context);
      if (result.failure != null) {
        _setStatus('${chrome.statusReloadFailed} '
            '(${result.failure!.code})', isError: true);
      } else {
        _dismissedConflictKey = null;
        _setStatus(chrome.actionReload, isError: false);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// The banner's adopt: reload through the controller. The
  /// draft is KEPT (amendment 8 — a reread never drops
  /// the user's work); the conflict state and the banner clear.
  Future<void> _adoptConflict() => _reload();

  void _setStatus(String text, {required bool isError}) {
    _statusMessage = text;
    _statusIsError = isError;
  }

  // -- structural affordance gating ------------------------------------------

  /// Whether the row offers the inline ADD mini-form (slice 3c):
  ///
  ///  * a CONTAINER row whose container takes new entries —
  ///    an array with an item declaration (append `add /list/-`) or an
  ///    object with `additional_children` (dynamic key
  ///    `add /obj/key`) — gated by the controller's `canAdd`
  ///    RENDER hint;
  ///  * an ABSENT declared row (the 3b mount point): creating
  ///    the key is `add` AT the key's own pointer, governed by
  ///    the declared node itself plus the parent container hint.
  ///
  /// `canAdd` alone is NOT enough: the descriptor governs a hidden
  /// secret subtree (the projection only dropped its VALUES), so
  /// `canAdd` can answer true for a row the snapshot WITHHOLDS — the
  /// binding's `secretHiddenHere` (the snapshot's own redaction
  /// report, mirroring 3b's secret logic) removes every structural
  /// affordance from such a row. The service stays the true
  /// authority on apply (HUI-09) either way.
  bool _offersAdd(String path, _TreeModel model) {
    final binding = model[path];
    if (binding == null || binding.secretHiddenHere) return false;
    final node = binding.node;
    if (node == null) return false; // undeclared: drop vocabulary (3d+)
    if (binding.isContainer) {
      if (!widget.controller.canAdd(path)) return false;
      return switch (node.type) {
        'array' => node.itemNode != null,
        'object' => node.additionalChildren != null,
        _ => false,
      };
    }
    // The absent-keys-view row: the 3b placeholder mount point.
    if (!binding.absent || path.isEmpty) return false;
    if (node.readOnly || node.hasConst) return false;
    if (subtreeHasSecret(node) &&
        !widget.controller.principal.has(AisetPermission.editSecret)) {
      return false;
    }
    return widget.controller.canAdd(parentPointerText(path));
  }

  /// Whether the row offers remove: the `canRemove` hint AND not
  /// a withheld-secret row. `canRemove` already carries the
  /// authorized-view PRESENCE (a row that is absent or redacted has
  /// no view position), so the conjunction stays honest for both.
  bool _offersRemove(String path, _TreeModel model) {
    final binding = model[path];
    if (path.isEmpty || binding == null || binding.secretHiddenHere) return false;
    return widget.controller.canRemove(path);
  }

  /// Whether the row offers rename: the `canRename` hint (which
  /// requires an OBJECT parent and a present, non-fixed, non-protected
  /// key in the authorized view) AND not a hidden row.
  bool _offersRename(String path, _TreeModel model) {
    final binding = model[path];
    if (path.isEmpty || binding == null || binding.secretHiddenHere) return false;
    return widget.controller.canRename(path);
  }

  /// The move up/down availability of the row. The
  /// simple up/down PAIR is the documented choice for the
  /// multi-step move gesture (no drag machinery this slice):
  /// the `canMove` hint carries the write/secret/array gates and
  /// the authorized presence, the stored array length
  /// carries the neighbor bounds, and a hidden-secret row gets
  /// neither affordance.
  ({bool up, bool down}) _moveBounds(String path, _TreeModel model) {
    const none = (up: false, down: false);
    final binding = model[path];
    if (path.isEmpty || binding == null || binding.secretHiddenHere) return none;
    if (!widget.controller.canMove(path)) return none;
    final split = _splitPointerSafe(path);
    final index = split == null ? null : int.tryParse(split.token);
    if (split == null || index == null) return none;
    final container = widget.controller.snapshot?.storedAt(split.parentPointer);
    final length = container is List ? container.length : 0;
    return (up: index > 0, down: index + 1 < length);
  }

  // -- structural staging (batch-level atomicity, amendment 8) ---------------

  /// Stages one ADD affordance submission. Three shapes:
  ///
  ///  * an ABSENT declared row (leaf or container, the 3b mount
  ///    point): `add` AT the row's own pointer — the key IS the
  ///    row, the form asks no key text. An empty value
  ///    buffer on an absent CONTAINER row creates the container's
  ///    empty literal (`{}` / `[]`) — the honest first half of a
  ///    create-then-fill batch;
  ///  * a present ARRAY container: append via the core's `/list/-`
  ///    marker (the same token `AisetOperation.add` documents and
  ///    `_authorizeAdd` requires);
  ///  * a present dynamic-keyed OBJECT container: `add /obj/<key>`
  ///    with the typed key.
  ///
  /// The value is RAW STORED text exactly like the 3b scalar
  /// editor, so a `${VAR}` token stays a token. Staging only — the
  /// SERVICE applies the whole draft atomically on Apply
  /// (`SPEC.md` amendment 8; never stage-and-apply per click).
  Future<void> _submitAdd(
      String rowPath, _TreeModel model, String key, String value) async {
    final binding = model[rowPath];
    if (binding == null) return;
    final node = binding.node;
    final String path;
    final DescriptorNode? valueNode;
    if (!binding.isContainer || binding.absent) {
      path = rowPath; // create the row itself
      valueNode = node;
    } else if (node?.type == 'array') {
      path = '$rowPath/$_appendMarker';
      valueNode = node?.itemNode;
    } else {
      if (key.isEmpty) return; // a dynamic object needs a key
      path = '$rowPath/${_escapeToken(key)}';
      valueNode = node?.additionalChildren;
    }
    final submitted = _addSubmission(valueNode, value);
    if (submitted == null && binding.isContainer && binding.absent) {
      // The empty-buffer container create described above.
      await _stageAndValidate([
        AisetOperation(
          kind: AisetOperationKind.add,
          path: path,
          valueText: node?.type == 'array' ? '[]' : '{}',
        ),
      ]);
      return;
    }
    await _stageAndValidate([
      AisetOperation(
        kind: AisetOperationKind.add,
        path: path,
        valueText: submitted,
      ),
    ]);
  }

  /// Stages a per-row REMOVE of the row's own pointer.
  Future<void> _submitRemove(String path) => _stageAndValidate([
        AisetOperation(kind: AisetOperationKind.remove, path: path),
      ]);

  /// Stages a per-row RENAME: the object member at [path]
  /// gets the new key (non-empty is the local contract; the key's
  /// governance is the SERVICE's, HUI-09). A rename of a
  /// DYNAMIC key is `rename` in place — never
  /// remove-plus-add (`SPEC.md` amendment 8).
  Future<void> _submitRename(String path, String newKey) async {
    final split = _splitPointerSafe(path);
    if (split == null || newKey.isEmpty || split.token == newKey) return;
    await _stageAndValidate([
      AisetOperation(kind: AisetOperationKind.rename, path: path, to: newKey),
    ]);
  }

  /// Stages a move of the array item at [path] one slot in [delta]
  /// (up = -1, down = +1) with the core's `move` vocabulary:
  /// `from` = the source item, `path` = the TARGET INDEX
  /// pointer; `applyMove` uses only the index token of the
  /// target and takes the item's comments with it.
  Future<void> _stageMove(String path, int delta) async {
    final split = _splitPointerSafe(path);
    if (split == null) return;
    final index = int.tryParse(split.token);
    if (index == null) return;
    final target = index + delta;
    if (target < 0) return; // the up affordance is bounded off
    await _stageAndValidate([
      AisetOperation(
        kind: AisetOperationKind.move,
        from: path,
        path: '${split.parentPointer}/$target',
      ),
    ]);
  }

  /// The `AisetOperation.valueText` of an add submission: the
  /// SAME stored-text rule as the 3b scalar editor — a string
  /// node submits JSON5-quoted text (a quoted `"${VAR}"`
  /// re-parses as a placeholder token), a container/other node
  /// submits the raw JSON5 text the user typed (`5`,
  /// `true`, `{}`, `[1, 2]`). `null` answers an empty
  /// buffer — incomplete local input stays the editing
  /// buffer (amendment 17); the service re-validates every
  /// submission (HUI-09).
  String? _addSubmission(DescriptorNode? node, String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return null;
    return switch (node?.type ?? 'any') {
      'string' => jsonEncode(value),
      _ => trimmed,
    };
  }

  ({String parentPointer, String token})? _splitPointerSafe(String path) {
    try {
      return splitPointer(path);
    } on Object {
      return null;
    }
  }

  // -- expansion ------------------------------------------------------------------

  /// The expansion model. The controller's flags are VIEW HINTS it
  /// stores (amendment 15's command list, served headlessly); the
  /// per-row taps are widget state layered on top:
  ///
  ///  * by default (and after [AisetEditorController.expandAll]) every
  ///    container is open EXCEPT the subtrees under [_collapsed];
  ///  * after [AisetEditorController.collapseAll] only the pointers in
  ///    [_openExplicitly] and their ancestor chains are open — a tap
  ///    in a collapsed tree reveals one level at a time down to
  ///    the tapped node;
  ///  * a hint TRANSITION resets the other layer, so
  ///    `collapseAll()` then `expandAll()` really shows every row
  ///    again.
  ///
  /// The sets can only name positions the CURRENT model holds, so a
  /// stale pointer from a removed subtree is inert.
  void _syncExpansionHints(AisetEditorController controller) {
    if (controller.allExpanded != _lastAllExpanded) {
      _lastAllExpanded = controller.allExpanded;
      if (controller.allExpanded) _collapsed.clear();
    }
    if (controller.allCollapsed != _lastAllCollapsed) {
      _lastAllCollapsed = controller.allCollapsed;
      if (controller.allCollapsed) {
        _openExplicitly.clear();
        _collapsed.clear();
      }
    }
  }

  Set<String> _openContainerSet(_TreeModel model) {
    final controller = widget.controller;
    if (controller.allCollapsed) {
      return {for (final path in model.order) if (_openExplicitly.contains(path)) path};
    }
    final open = <String>{for (final path in model.order) path};
    for (final path in _collapsed) {
      open.removeAll(_subtree(model, path));
    }
    return open;
  }

  void _toggleExpansion(
      AisetEditorController controller, _TreeModel model, String path) {
    if (controller.allCollapsed) {
      if (_openExplicitly.contains(path)) {
        _openExplicitly.removeAll(_subtree(model, path));
      } else {
        // Reveal the tapped node AND its ancestor chain: a
        // collapsed tree opens level by level down to it.
        _openExplicitly.addAll(
            pointerPrefixes(path).where(model.rowsByKey.containsKey));
      }
      return;
    }
    if (_collapsed.contains(path)) {
      _collapsed.remove(path);
    } else {
      _collapsed.add(path);
    }
  }

  static Set<String> _subtree(_TreeModel model, String path) {
    if (path.isEmpty) return {for (final candidate in model.order) candidate};
    final prefix = '$path/';
    return {
      for (final candidate in model.order)
        if (candidate == path || candidate.startsWith(prefix)) candidate,
    };
  }

  // -- host-environment minimum -----------------------------------------------------

  // Slice 3e-ii factored the Directionality/MediaQuery/chrome
  // injection and the chrome lookup out into
  // `aiset_host_basics.dart` (`ensureHostBasics`, `chromeOf`) so the
  // editor and the shells share one mechanism; DECISION(l10n-ancestor)
  // documents it there.
}

/// The placeholder while the first snapshot load runs.
class _StatusPlaceholder extends StatelessWidget {
  const _StatusPlaceholder();

  @override
  Widget build(BuildContext context) {
    final paint = AisetPaint.of(context);
    return Padding(
      padding: EdgeInsets.all(paint.spacing.inset),
      // S4f: a plain status line names its role — the caption
      // shape in the secondary text role (amendment 48.1:
      // no line of the shell may fall back to the ambient style).
      child: Text(
        chromeOf(context).statusLoading,
        key: const ValueKey<String>('aiset-editor-status'),
        style: paint.typography.caption
            .merge(TextStyle(color: paint.secondaryText)),
      ),
    );
  }
}

/// The document-level invalid-on-disk banner. The reason text is the
/// SNAPSHOT's own `invalidReason` — rule names and pointers, never a
/// configured value (`SPEC.md` amendments 2 and 26).
class _DocumentBanner extends StatelessWidget {
  const _DocumentBanner({required this.reason});

  final String reason;

  @override
  Widget build(BuildContext context) {
    final paint = AisetPaint.of(context);
    return Padding(
      padding: EdgeInsets.symmetric(
          horizontal: paint.spacing.inset, vertical: paint.spacing.rowGap),
      child: Text(
        reason,
        key: const ValueKey<String>('aiset-editor-banner'),
        // S4f: the banner names its shape, not only its color:
        // a color-only style used to take the ambient size.
        // T-91c2 (R5): the color resolves through the scheme
        // (`error`), the shape stays the extension's.
        style: paint.typography.caption
            .merge(TextStyle(color: paint.error)),
      ),
    );
  }
}
